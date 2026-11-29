// filesama.thumbnail.service.pas — asynchronous thumbnail worker queue and LRU memory cache
// Copyright (c) 2026 Dio Affriza — SPDX-License-Identifier: MPL-2.0

unit FileSama.Thumbnail.Service;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, syncobjs,
  Floria.Image.Core,
  ftpas.types, ftpas.api, ftpas.canvas,
  FileSama.Thumbnail.Xdg,
  FileSama.Thumbnail.Generator;

type
  TThumbnailService = class;

  TThumbnailReadyCallback = procedure(const AFilePath: string; ABitmap: TFtBitmap) of object;

  TThumbnailWorkItem = class
  public
    FilePath     : string;
    MTime        : Int64;
    TargetPixels : Integer;
    DarkMode     : Boolean;
    GenerationId : Integer;
    constructor Create(const APath: string; AMTime: Int64; ATargetPx: Integer; ADark: Boolean; AGen: Integer);
  end;

  TThumbnailWorkerThread = class(TThread)
  private
    FService      : TThumbnailService;
    FCurrentItem  : TThumbnailWorkItem;
    FResultBmp    : TFtBitmap;
    FDeliverPath  : string;
    procedure DoDeliver();
  protected
    procedure Execute(); override;
  public
    constructor Create(AService: TThumbnailService);
    destructor Destroy(); override;
  end;

  TThumbnailService = class
  private
    FLock         : TCriticalSection;
    FWorkEvent    : PRTLEvent;
    FQueue        : TFPList;
    FWorkers      : array[0..1] of TThumbnailWorkerThread;
    FMemCache     : TStringList;
    FLruKeys      : TStringList;
    FMaxCacheCount: Integer;
    FListeners    : TFPList;
    FGenerationId : Integer;
    FShuttingDown : Boolean;

    function  MakeCacheKey(const AFilePath: string; ATargetPixels: Integer; ASourceMTime: Int64): string;
    procedure EvictOldest();
    function  GetNextWorkItem(): TThumbnailWorkItem;
  public
    constructor Create(AMaxCache: Integer = 256);
    destructor Destroy(); override;

    function  GetCachedBitmap(const AFilePath: string; ATargetPixels: Integer; ASourceMTime: Int64): TFtBitmap;
    procedure PutCachedBitmap(const AKey: string; ABitmap: TFtBitmap);
    procedure Enqueue(const AFilePath: string; ASourceMTime: Int64; ATargetPixels: Integer; ADarkMode: Boolean);
    procedure CancelPending();
    procedure ClearCache();

    procedure RegisterListener(ACallback: TThumbnailReadyCallback);
    procedure UnregisterListener(ACallback: TThumbnailReadyCallback);
    procedure NotifyListeners(const AFilePath: string; ABitmap: TFtBitmap);

    property GenerationId: Integer read FGenerationId;
    property ShuttingDown: Boolean read FShuttingDown;
  end;

function GetSharedThumbnailService(): TThumbnailService;

implementation

var
  GSharedService: TThumbnailService = nil;

function GetSharedThumbnailService(): TThumbnailService;
begin
  if GSharedService = nil then
    GSharedService := TThumbnailService.Create();
  Result := GSharedService;
end;

type
  PCallbackMethod = ^TThumbnailReadyCallback;

{ TThumbnailWorkItem }

constructor TThumbnailWorkItem.Create(const APath: string; AMTime: Int64; ATargetPx: Integer; ADark: Boolean; AGen: Integer);
begin
  inherited Create();
  FilePath := APath;
  MTime := AMTime;
  TargetPixels := ATargetPx;
  DarkMode := ADark;
  GenerationId := AGen;
end;

{ TThumbnailWorkerThread }

constructor TThumbnailWorkerThread.Create(AService: TThumbnailService);
begin
  inherited Create(False);
  FService := AService;
  FreeOnTerminate := False;
end;

destructor TThumbnailWorkerThread.Destroy();
begin
  inherited Destroy();
end;

procedure TThumbnailWorkerThread.DoDeliver();
begin
  if (FResultBmp <> nil) and (FService <> nil) and not FService.ShuttingDown then
  begin
    if (FCurrentItem <> nil) and (FCurrentItem.GenerationId = FService.GenerationId) then
    begin
      FService.PutCachedBitmap(FService.MakeCacheKey(FCurrentItem.FilePath, FCurrentItem.TargetPixels, FCurrentItem.MTime), FResultBmp);
      FService.NotifyListeners(FDeliverPath, FResultBmp);
    end
    else
    begin
      // Stale generation, discard bitmap
      FResultBmp.Free();
      FResultBmp := nil;
    end;
  end;
end;

procedure TThumbnailWorkerThread.Execute();
var
  item: TThumbnailWorkItem;
  badge: TThumbnailBadge;
  rawImg: TFloriaImage;
begin
  while not Terminated do
  begin
    item := FService.GetNextWorkItem();
    if item = nil then
    begin
      if Terminated or FService.ShuttingDown then Break;
      RTLEventWaitFor(FService.FWorkEvent, 100);
      Continue;
    end;

    FCurrentItem := item;
    FResultBmp := nil;
    FDeliverPath := item.FilePath;

    try
      // Check generation validity before beginning work
      if (item.GenerationId = FService.GenerationId) and not FService.ShuttingDown then
      begin
        rawImg := TThumbnailGenerator.GetOrGenerateThumbnail(
          item.FilePath, item.MTime, item.TargetPixels, item.DarkMode, badge);

        if rawImg <> nil then
        begin
          try
            if (item.GenerationId = FService.GenerationId) and not FService.ShuttingDown then
            begin
              FResultBmp := TFtBitmap.CreateFromBGRA(rawImg.PixelBuffer, rawImg.Width, rawImg.Height);
              Synchronize(@DoDeliver);
            end;
          finally
            rawImg.Free();
          end;
        end;
      end;
    finally
      item.Free();
      FCurrentItem := nil;
    end;
  end;
end;

{ TThumbnailService }

constructor TThumbnailService.Create(AMaxCache: Integer);
var
  i: Integer;
begin
  inherited Create();
  FLock := TCriticalSection.Create();
  FWorkEvent := RTLEventCreate();
  FQueue := TFPList.Create();
  FMemCache := TStringList.Create();
  FMemCache.Sorted := True;
  FMemCache.Duplicates := dupIgnore;
  FLruKeys := TStringList.Create();
  FListeners := TFPList.Create();
  FMaxCacheCount := AMaxCache;
  FGenerationId := 1;
  FShuttingDown := False;

  for i := Low(FWorkers) to High(FWorkers) do
    FWorkers[i] := TThumbnailWorkerThread.Create(Self);
end;

destructor TThumbnailService.Destroy();
var
  i: Integer;
  item: TThumbnailWorkItem;
  cbPtr: PCallbackMethod;
begin
  FShuttingDown := True;
  CancelPending();

  for i := Low(FWorkers) to High(FWorkers) do
  begin
    if FWorkers[i] <> nil then
      FWorkers[i].Terminate();
  end;

  for i := Low(FWorkers) to High(FWorkers) do
  begin
    if FWorkers[i] <> nil then
    begin
      RTLEventSetEvent(FWorkEvent);
      FWorkers[i].WaitFor();
      FWorkers[i].Free();
      FWorkers[i] := nil;
    end;
  end;

  RTLEventDestroy(FWorkEvent);

  FLock.Enter();
  try
    for i := 0 to FQueue.Count - 1 do
    begin
      item := TThumbnailWorkItem(FQueue[i]);
      item.Free();
    end;
    FQueue.Free();

    ClearCache();
    FMemCache.Free();
    FLruKeys.Free();

    for i := 0 to FListeners.Count - 1 do
    begin
      cbPtr := PCallbackMethod(FListeners[i]);
      Dispose(cbPtr);
    end;
    FListeners.Free();
  finally
    FLock.Leave();
    FLock.Free();
  end;

  inherited Destroy();
end;

function TThumbnailService.MakeCacheKey(const AFilePath: string; ATargetPixels: Integer; ASourceMTime: Int64): string;
begin
  Result := Format('%s@%d@%d', [AFilePath, ATargetPixels, ASourceMTime]);
end;

function TThumbnailService.GetCachedBitmap(const AFilePath: string; ATargetPixels: Integer; ASourceMTime: Int64): TFtBitmap;
var
  key: string;
  idx, lruIdx: Integer;
begin
  Result := nil;
  key := MakeCacheKey(AFilePath, ATargetPixels, ASourceMTime);

  FLock.Enter();
  try
    idx := FMemCache.IndexOf(key);
    if idx >= 0 then
    begin
      Result := TFtBitmap(FMemCache.Objects[idx]);
      // Update LRU position: move to tail
      lruIdx := FLruKeys.IndexOf(key);
      if lruIdx >= 0 then
      begin
        FLruKeys.Delete(lruIdx);
        FLruKeys.Add(key);
      end;
    end;
  finally
    FLock.Leave();
  end;
end;

procedure TThumbnailService.PutCachedBitmap(const AKey: string; ABitmap: TFtBitmap);
var
  idx: Integer;
begin
  FLock.Enter();
  try
    idx := FMemCache.IndexOf(AKey);
    if idx >= 0 then
    begin
      // Key already cached, free old bitmap if different
      if FMemCache.Objects[idx] <> ABitmap then
      begin
        TFtBitmap(FMemCache.Objects[idx]).Free();
        FMemCache.Objects[idx] := ABitmap;
      end;
    end
    else
    begin
      if FMemCache.Count >= FMaxCacheCount then
        EvictOldest();

      FMemCache.AddObject(AKey, ABitmap);
      FLruKeys.Add(AKey);
    end;
  finally
    FLock.Leave();
  end;
end;

procedure TThumbnailService.EvictOldest();
var
  oldKey: string;
  idx: Integer;
  oldBmp: TFtBitmap;
begin
  if FLruKeys.Count = 0 then Exit;
  oldKey := FLruKeys[0];
  FLruKeys.Delete(0);

  idx := FMemCache.IndexOf(oldKey);
  if idx >= 0 then
  begin
    oldBmp := TFtBitmap(FMemCache.Objects[idx]);
    FMemCache.Delete(idx);
    if oldBmp <> nil then
      oldBmp.Free();
  end;
end;

procedure TThumbnailService.Enqueue(const AFilePath: string; ASourceMTime: Int64; ATargetPixels: Integer; ADarkMode: Boolean);
var
  item: TThumbnailWorkItem;
  key: string;
  i: Integer;
begin
  if FShuttingDown then Exit;
  if not TThumbnailGenerator.CanGenerate(AFilePath) then Exit;

  key := MakeCacheKey(AFilePath, ATargetPixels, ASourceMTime);

  FLock.Enter();
  try
    // Check if already in memory
    if FMemCache.IndexOf(key) >= 0 then Exit;

    // Check if already queued
    for i := 0 to FQueue.Count - 1 do
    begin
      item := TThumbnailWorkItem(FQueue[i]);
      if (item.FilePath = AFilePath) and (item.TargetPixels = ATargetPixels) and (item.MTime = ASourceMTime) then
        Exit;
    end;

    item := TThumbnailWorkItem.Create(AFilePath, ASourceMTime, ATargetPixels, ADarkMode, FGenerationId);
    FQueue.Add(item);
    RTLEventSetEvent(FWorkEvent);
  finally
    FLock.Leave();
  end;
end;

function TThumbnailService.GetNextWorkItem(): TThumbnailWorkItem;
begin
  Result := nil;
  FLock.Enter();
  try
    while (FQueue.Count > 0) do
    begin
      Result := TThumbnailWorkItem(FQueue[0]);
      FQueue.Delete(0);
      if Result.GenerationId = FGenerationId then
        Exit
      else
      begin
        Result.Free();
        Result := nil;
      end;
    end;
  finally
    FLock.Leave();
  end;
end;

procedure TThumbnailService.CancelPending();
var
  i: Integer;
  item: TThumbnailWorkItem;
begin
  FLock.Enter();
  try
    Inc(FGenerationId);
    for i := 0 to FQueue.Count - 1 do
    begin
      item := TThumbnailWorkItem(FQueue[i]);
      item.Free();
    end;
    FQueue.Clear();
  finally
    FLock.Leave();
  end;
end;

procedure TThumbnailService.ClearCache();
var
  i: Integer;
  bmp: TFtBitmap;
begin
  FLock.Enter();
  try
    for i := 0 to FMemCache.Count - 1 do
    begin
      bmp := TFtBitmap(FMemCache.Objects[i]);
      if bmp <> nil then
        bmp.Free();
    end;
    FMemCache.Clear();
    FLruKeys.Clear();
  finally
    FLock.Leave();
  end;
end;

procedure TThumbnailService.RegisterListener(ACallback: TThumbnailReadyCallback);
var
  cbPtr: PCallbackMethod;
begin
  FLock.Enter();
  try
    New(cbPtr);
    cbPtr^ := ACallback;
    FListeners.Add(cbPtr);
  finally
    FLock.Leave();
  end;
end;

procedure TThumbnailService.UnregisterListener(ACallback: TThumbnailReadyCallback);
var
  i: Integer;
  cbPtr: PCallbackMethod;
begin
  FLock.Enter();
  try
    for i := FListeners.Count - 1 downto 0 do
    begin
      cbPtr := PCallbackMethod(FListeners[i]);
      if (TMethod(cbPtr^).Code = TMethod(ACallback).Code) and
         (TMethod(cbPtr^).Data = TMethod(ACallback).Data) then
      begin
        Dispose(cbPtr);
        FListeners.Delete(i);
      end;
    end;
  finally
    FLock.Leave();
  end;
end;

procedure TThumbnailService.NotifyListeners(const AFilePath: string; ABitmap: TFtBitmap);
var
  i: Integer;
  cbPtr: PCallbackMethod;
  listenersCopy: array of TThumbnailReadyCallback;
  count: Integer;
begin
  FLock.Enter();
  try
    count := FListeners.Count;
    SetLength(listenersCopy, count);
    for i := 0 to count - 1 do
    begin
      cbPtr := PCallbackMethod(FListeners[i]);
      listenersCopy[i] := cbPtr^;
    end;
  finally
    FLock.Leave();
  end;

  for i := 0 to count - 1 do
  begin
    try
      listenersCopy[i](AFilePath, ABitmap);
    except
    end;
  end;
end;

finalization
  if GSharedService <> nil then
  begin
    GSharedService.Free();
    GSharedService := nil;
  end;

end.