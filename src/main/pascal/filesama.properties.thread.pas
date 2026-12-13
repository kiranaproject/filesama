// filesama.properties.thread.pas — asynchronous recursive directory size and item counter
// Copyright (c) 2026 Dio Affriza — SPDX-License-Identifier: MPL-2.0

unit FileSama.Properties.Thread;

interface

uses
  Classes, SysUtils, Generics.Collections, IO.Files, Floria.Toolkit.Types;

type
  TDirectorySizeProgressCallback = procedure(Sender: TObject; ATotalBytes, AFileCount, ADirCount: Int64; AIsFinished: Boolean) of object;

  TDirectorySizeThread = class(TThread)
  private
    FPaths         : array of string;
    FLock          : TCriticalSection;
    FTotalBytes    : Int64;
    FFileCount     : Int64;
    FDirCount      : Int64;
    FLastSyncTime  : UInt64;
    FOnProgress    : TDirectorySizeProgressCallback;
    FIsFinished    : Boolean;
    FPendingNotify : Boolean;

    procedure MarkProgressDirty();
    procedure TraverseDirectory(const ADir: string);
  protected
    procedure Execute(); override;
  public
    constructor Create(const APath: string; AOnProgress: TDirectorySizeProgressCallback); reintroduce;
    constructor CreateMulti(const APaths: array of string; AOnProgress: TDirectorySizeProgressCallback);
    destructor Destroy(); override;

    { Invokes OnProgress on the caller thread if new progress has arrived }
    procedure PollProgress();

    property TotalBytes: Int64 read FTotalBytes;
    property FileCount: Int64 read FFileCount;
    property DirCount: Int64 read FDirCount;
    property IsFinished: Boolean read FIsFinished;
    property OnProgress: TDirectorySizeProgressCallback read FOnProgress write FOnProgress;
  end;

implementation

constructor TDirectorySizeThread.Create(const APath: string; AOnProgress: TDirectorySizeProgressCallback);
begin
  inherited Create(True); // Suspended
  FreeOnTerminate := False;
  FLock := TCriticalSection.Create();
  SetLength(FPaths, 1);
  FPaths[0] := APath;
  FOnProgress := AOnProgress;
  FTotalBytes := 0;
  FFileCount := 0;
  FDirCount := 0;
  FIsFinished := False;
  FPendingNotify := False;
  FLastSyncTime := 0;
  Start();
end;

constructor TDirectorySizeThread.CreateMulti(const APaths: array of string; AOnProgress: TDirectorySizeProgressCallback);
var
  i: Int32;
begin
  inherited Create(True); // Suspended
  FreeOnTerminate := False;
  FLock := TCriticalSection.Create();
  SetLength(FPaths, Length(APaths));
  for i := 0 to High(APaths) do
    FPaths[i] := APaths[i];
  FOnProgress := AOnProgress;
  FTotalBytes := 0;
  FFileCount := 0;
  FDirCount := 0;
  FIsFinished := False;
  FPendingNotify := False;
  FLastSyncTime := 0;
  Start();
end;

destructor TDirectorySizeThread.Destroy();
begin
  Terminate();
  WaitFor();
  SetLength(FPaths, 0);
  if FLock <> nil then
  begin
    FLock.Free();
    FLock := nil;
  end;
  inherited Destroy();
end;

procedure TDirectorySizeThread.MarkProgressDirty();
begin
  FLock.Enter();
  try
    FPendingNotify := True;
  finally
    FLock.Leave();
  end;
end;

procedure TDirectorySizeThread.PollProgress();
var
  shouldNotify: Boolean;
  totBytes, fileCnt, dirCnt: Int64;
  finished: Boolean;
begin
  shouldNotify := False;
  FLock.Enter();
  try
    if FPendingNotify then
    begin
      shouldNotify := True;
      FPendingNotify := False;
      totBytes := FTotalBytes;
      fileCnt := FFileCount;
      dirCnt := FDirCount;
      finished := FIsFinished;
    end;
  finally
    FLock.Leave();
  end;

  if shouldNotify and Assigned(FOnProgress) then
    FOnProgress(Self, totBytes, fileCnt, dirCnt, finished);
end;

procedure TDirectorySizeThread.TraverseDirectory(const ADir: string);
var
  entries: TList<TDirEntry>;
  entry: TDirEntry;
  i: Int32;
  fullChild: string;
  nowTick: UInt64;
begin
  if Terminated then Exit;

  try
    entries := ListDirectory(ADir);
  except
    entries := nil;
  end;
  if entries = nil then Exit;

  try
    for i := 0 to entries.Count - 1 do
    begin
      if Terminated then Break;
      entry := entries[i];
      fullChild := IncludeTrailingPathDelimiter(ADir) + entry.Name;

      if entry.Kind = fkSymlink then
      begin
        // Count symlink as file, do not follow recursively
        Inc(FFileCount);
        Inc(FTotalBytes, entry.Size);
      end
      else if entry.Kind = fkDirectory then
      begin
        Inc(FDirCount);
        TraverseDirectory(fullChild);
      end
      else
      begin
        Inc(FFileCount);
        Inc(FTotalBytes, entry.Size);
      end;

      nowTick := GetTickCount64();
      if (nowTick - FLastSyncTime) >= 100 then
      begin
        FLastSyncTime := nowTick;
        MarkProgressDirty();
      end;
    end;
  finally
    entries.Free();
  end;
end;

procedure TDirectorySizeThread.Execute();
var
  i: Int32;
  kind: TFileKind;
  sz: Int64;
  p: string;
begin
  FLastSyncTime := GetTickCount64();

  for i := 0 to High(FPaths) do
  begin
    if Terminated then Break;
    p := FPaths[i];
    if p = '' then Continue;

    kind := GetFileKind(p, False);
    if kind = fkDirectory then
    begin
      if Length(FPaths) > 1 then
        Inc(FDirCount);
      TraverseDirectory(p);
    end
    else if kind <> fkNone then
    begin
      Inc(FFileCount);
      if kind = fkFile then
      begin
        sz := FileSize(p);
        if sz > 0 then
          Inc(FTotalBytes, sz);
      end;
    end;
  end;

  FLock.Enter();
  try
    FIsFinished := True;
    if not Terminated then
      FPendingNotify := True;
  finally
    FLock.Leave();
  end;
end;

end.
