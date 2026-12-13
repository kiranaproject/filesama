// filesama.thumbnail.service.pas — asynchronous thumbnail worker queue and LRU memory cache
// Copyright (c) 2026 Dio Affriza — SPDX-License-Identifier: MPL-2.0

unit FileSama.Thumbnail.Service;

interface

uses
  Classes, SysUtils, Generics.Collections,
  Floria.Image.Core,
  Floria.Toolkit,
  Floria.Toolkit.Types,
  FileSama.Thumbnail.Xdg,
  FileSama.Thumbnail.Generator;

type
  TThumbnailService = class;

  TThumbnailReadyCallback = procedure(const AFilePath: string; ABitmap: TFtBitmap) of object;

  TThumbnailWorkItem = class
  public
    FilePath     : string;
    MTime        : Int64;
    TargetPixels : Int32;
    DarkMode     : Boolean;
    GenerationId : Int32;
    constructor Create(const APath: string; AMTime: Int64; ATargetPx: Int32; ADark: Boolean; AGen: Int32);
  end;

  TThumbnailDelivery = class
  public
    FilePath     : string;
    CacheKey     : string;
    GenerationId : Int32;
    Image        : TFloriaImage;
    constructor Create(const APath, ACacheKey: string; AGen: Int32; AImg: TFloriaImage);
    destructor Destroy(); override;
  end;

  TThumbnailWorkerThread = class(TThread)
  private
    FService : TThumbnailService;
  protected
    procedure Execute(); override;
  public
    constructor Create(AService: TThumbnailService);
    destructor Destroy(); override;
  end;

  TThumbnailService = class
  private
    FLock         : TCriticalSection;
    FWorkEvent    : TEvent;
    FQueue        : TList<TThumbnailWorkItem>;
    FPending      : TList<TThumbnailDelivery>;
    FWorkers      : array[0..1] of TThumbnailWorkerThread;
    FMemCache     : TDictionary<string, TFtBitmap>;
    FLruKeys      : TList<string>;
    FMaxCacheCount: Int32;
    FListeners    : TList<TMethod>;
    FGenerationId : Int32;
    FShuttingDown : Boolean;

    function  MakeCacheKey(const AFilePath: string; ATargetPixels: Int32; ASourceMTime: Int64): string;
    procedure EvictOldest();
    function  GetNextWorkItem(): TThumbnailWorkItem;
    procedure QueueDelivery(AItem: TThumbnailWorkItem; AImage: TFloriaImage);
    function  HandleRuntimeTick(ANowMs: UInt64; out ANextDelayMs: Int32): Boolean;
  public
    constructor Create(AMaxCache: Int32 = 256);
    destructor Destroy(); override;

    function  GetCachedBitmap(const AFilePath: string; ATargetPixels: Int32; ASourceMTime: Int64): TFtBitmap;
    procedure PutCachedBitmap(const AKey: string; ABitmap: TFtBitmap);
    procedure Enqueue(const AFilePath: string; ASourceMTime: Int64; ATargetPixels: Int32; ADarkMode: Boolean);
    procedure CancelPending();
    procedure ClearCache();
    procedure PollDeliveries();

    procedure RegisterListener(ACallback: TThumbnailReadyCallback);
    procedure UnregisterListener(ACallback: TThumbnailReadyCallback);
    procedure NotifyListeners(const AFilePath: string; ABitmap: TFtBitmap);

    property GenerationId: Int32 read FGenerationId;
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

{ TThumbnailWorkItem }

constructor TThumbnailWorkItem.Create(const APath: string; AMTime: Int64; ATargetPx: Int32; ADark: Boolean; AGen: Int32);
begin
  inherited Create();
  FilePath := APath;
  MTime := AMTime;
  TargetPixels := ATargetPx;
  DarkMode := ADark;
  GenerationId := AGen;
end;

{ TThumbnailDelivery }

constructor TThumbnailDelivery.Create(const APath, ACacheKey: string; AGen: Int32; AImg: TFloriaImage);
begin
  inherited Create();
  FilePath := APath;
  CacheKey := ACacheKey;
  GenerationId := AGen;
  Image := AImg;
end;

destructor TThumbnailDelivery.Destroy();
begin
  if Image <> nil then
  begin
    Image.Free();
    Image := nil;
  end;
  inherited Destroy();
end;

{ TThumbnailWorkerThread }

constructor TThumbnailWorkerThread.Create(AService: TThumbnailService);
begin
  inherited Create(True);
  FService := AService;
  FreeOnTerminate := False;
  Start();
end;

destructor TThumbnailWorkerThread.Destroy();
begin
  Terminate();
  WaitFor();
  inherited Destroy();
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
      FService.FWorkEvent.WaitFor(100);
      Continue;
    end;

    try
      if (item.GenerationId = FService.GenerationId) and not FService.ShuttingDown then
      begin
        rawImg := TThumbnailGenerator.GetOrGenerateThumbnail(
          item.FilePath, item.MTime, item.TargetPixels, item.DarkMode, badge);

        if rawImg <> nil then
        begin
          if (item.GenerationId = FService.GenerationId) and not FService.ShuttingDown then
            FService.QueueDelivery(item, rawImg)
          else
            rawImg.Free();
        end;
      end;
    finally
      item.Free();
    end;
  end;
end;

{ TThumbnailService }

constructor TThumbnailService.Create(AMaxCache: Int32);
var
  i: Int32;
begin
  inherited Create();
  FLock := TCriticalSection.Create();
  FWorkEvent := TEvent.Create(False, False);
  FQueue := TList<TThumbnailWorkItem>.Create();
  FPending := TList<TThumbnailDelivery>.Create();
  FMemCache := TDictionary<string, TFtBitmap>.Create();
  FLruKeys := TList<string>.Create();
  FListeners := TList<TMethod>.Create();
  FMaxCacheCount := AMaxCache;
  FGenerationId := 1;
  FShuttingDown := False;

  for i := Low(FWorkers) to High(FWorkers) do
    FWorkers[i] := TThumbnailWorkerThread.Create(Self);

  TFtApp.RegisterRuntimeTick(@HandleRuntimeTick);
end;

destructor TThumbnailService.Destroy();
var
  i: Int32;
begin
  FShuttingDown := True;
  TFtApp.UnregisterRuntimeTick(@HandleRuntimeTick);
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
      FWorkEvent.SetEvent();
      FWorkers[i].WaitFor();
      FWorkers[i] := nil;
    end;
  end;

  if FWorkEvent <> nil then
  begin
    FWorkEvent.Free();
    FWorkEvent := nil;
  end;

  FLock.Enter();
  try
    FQueue.Clear();
    FQueue.Free();
    FQueue := nil;

    FPending.Clear();
    FPending.Free();
    FPending := nil;

    ClearCache();
    FMemCache.Free();
    FMemCache := nil;
    FLruKeys.Free();
    FLruKeys := nil;

    FListeners.Clear();
    FListeners.Free();
    FListeners := nil;
  finally
    FLock.Leave();
    FLock.Free();
    FLock := nil;
  end;

  inherited Destroy();
end;

function TThumbnailService.HandleRuntimeTick(ANowMs: UInt64; out ANextDelayMs: Int32): Boolean;
begin
  PollDeliveries();
  ANextDelayMs := 50;
  Result := not FShuttingDown;
end;

procedure TThumbnailService.QueueDelivery(AItem: TThumbnailWorkItem; AImage: TFloriaImage);
var
  key: string;
  deliv: TThumbnailDelivery;
begin
  if (AItem = nil) or (AImage = nil) then Exit;
  key := MakeCacheKey(AItem.FilePath, AItem.TargetPixels, AItem.MTime);
  deliv := TThumbnailDelivery.Create(AItem.FilePath, key, AItem.GenerationId, AImage);
  FLock.Enter();
  try
    if FShuttingDown or (FPending = nil) or (AItem.GenerationId <> FGenerationId) then
      deliv.Free()
    else
      FPending.Add(deliv);
  finally
    FLock.Leave();
  end;
end;

procedure TThumbnailService.PollDeliveries();
var
  batch: TList<TThumbnailDelivery>;
  i: Int32;
  d: TThumbnailDelivery;
  bmp: TFtBitmap;
begin
  if FShuttingDown then Exit;

  batch := nil;
  FLock.Enter();
  try
    if (FPending <> nil) and (FPending.Count > 0) then
    begin
      batch := TList<TThumbnailDelivery>.Create();
      for i := 0 to FPending.Count - 1 do
        batch.Add(FPending[i]);
      FPending.Clear();
    end;
  finally
    FLock.Leave();
  end;

  if batch = nil then Exit;
  try
    for i := 0 to batch.Count - 1 do
    begin
      d := batch[i];
      if not FShuttingDown and (d.GenerationId = FGenerationId) and (d.Image <> nil) then
      begin
        bmp := TFtBitmap.CreateFromBGRA(d.Image.PixelBuffer, d.Image.Width, d.Image.Height);
        PutCachedBitmap(d.CacheKey, bmp);
        NotifyListeners(d.FilePath, bmp);
      end;
    end;
    batch.Clear();
  finally
    batch.Free();
  end;
end;

function TThumbnailService.MakeCacheKey(const AFilePath: string; ATargetPixels: Int32; ASourceMTime: Int64): string;
begin
  Result := Format('%s@%d@%d', [AFilePath, ATargetPixels, ASourceMTime]);
end;

function TThumbnailService.GetCachedBitmap(const AFilePath: string; ATargetPixels: Int32; ASourceMTime: Int64): TFtBitmap;
var
  key: string;
  lruIdx: Int32;
begin
  Result := nil;
  key := MakeCacheKey(AFilePath, ATargetPixels, ASourceMTime);

  FLock.Enter();
  try
    if FMemCache.TryGetValue(key, Result) then
    begin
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
begin
  FLock.Enter();
  try
    if FMemCache.ContainsKey(AKey) then
    begin
      FMemCache[AKey] := ABitmap;
    end
    else
    begin
      if FMemCache.Count >= FMaxCacheCount then
        EvictOldest();

      FMemCache.Add(AKey, ABitmap);
      FLruKeys.Add(AKey);
    end;
  finally
    FLock.Leave();
  end;
end;

procedure TThumbnailService.EvictOldest();
var
  oldKey: string;
begin
  if FLruKeys.Count = 0 then Exit;
  oldKey := FLruKeys[0];
  FLruKeys.Delete(0);
  FMemCache.Remove(oldKey);
end;

procedure TThumbnailService.Enqueue(const AFilePath: string; ASourceMTime: Int64; ATargetPixels: Int32; ADarkMode: Boolean);
var
  item: TThumbnailWorkItem;
  key: string;
  i: Int32;
begin
  if FShuttingDown then Exit;
  if not TThumbnailGenerator.CanGenerate(AFilePath) then Exit;

  key := MakeCacheKey(AFilePath, ATargetPixels, ASourceMTime);

  FLock.Enter();
  try
    if FMemCache.ContainsKey(key) then Exit;

    for i := 0 to FQueue.Count - 1 do
    begin
      item := FQueue[i];
      if (item.FilePath = AFilePath) and (item.TargetPixels = ATargetPixels) and (item.MTime = ASourceMTime) then
        Exit;
    end;

    item := TThumbnailWorkItem.Create(AFilePath, ASourceMTime, ATargetPixels, ADarkMode, FGenerationId);
    FQueue.Add(item);
    FWorkEvent.SetEvent();
  finally
    FLock.Leave();
  end;
end;

function TThumbnailService.GetNextWorkItem(): TThumbnailWorkItem;
begin
  Result := nil;
  FLock.Enter();
  try
    while FQueue.Count > 0 do
    begin
      Result := FQueue[0];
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
begin
  FLock.Enter();
  try
    Inc(FGenerationId);
    FQueue.Clear();
    if FPending <> nil then
      FPending.Clear();
  finally
    FLock.Leave();
  end;
end;

procedure TThumbnailService.ClearCache();
begin
  FLock.Enter();
  try
    if FMemCache <> nil then
      FMemCache.Clear();
    if FLruKeys <> nil then
      FLruKeys.Clear();
  finally
    FLock.Leave();
  end;
end;

procedure TThumbnailService.RegisterListener(ACallback: TThumbnailReadyCallback);
begin
  FLock.Enter();
  try
    FListeners.Add(TMethod(ACallback));
  finally
    FLock.Leave();
  end;
end;

procedure TThumbnailService.UnregisterListener(ACallback: TThumbnailReadyCallback);
var
  i: Int32;
  target, cur: TMethod;
begin
  target := TMethod(ACallback);
  FLock.Enter();
  try
    for i := FListeners.Count - 1 downto 0 do
    begin
      cur := FListeners[i];
      if (cur.Code = target.Code) and (cur.Data = target.Data) then
        FListeners.Delete(i);
    end;
  finally
    FLock.Leave();
  end;
end;

procedure TThumbnailService.NotifyListeners(const AFilePath: string; ABitmap: TFtBitmap);
var
  i, count: Int32;
  listenersCopy: array of TMethod;
  cb: TThumbnailReadyCallback;
begin
  FLock.Enter();
  try
    count := FListeners.Count;
    SetLength(listenersCopy, count);
    for i := 0 to count - 1 do
      listenersCopy[i] := FListeners[i];
  finally
    FLock.Leave();
  end;

  for i := 0 to count - 1 do
  begin
    try
      cb := TThumbnailReadyCallback(listenersCopy[i]);
      cb(AFilePath, ABitmap);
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
