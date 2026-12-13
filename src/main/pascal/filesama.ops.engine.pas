// filesama.ops.engine.pas — background thread worker engine for file operations
// Copyright (c) 2026 Dio Affriza — SPDX-License-Identifier: MPL-2.0

unit FileSama.Ops.Engine;

interface

uses
  Classes, SysUtils, StrUtils, DateUtils, Generics.Collections, IO.Files,
  Floria.DynLib, Floria.Toolkit.Types;

type
  TFileOpType = (fotCopy, fotMove, fotDelete, fotTrash);
  TFileOpStatus = (fosPending, fosScanning, fosRunning, fosPaused, fosWaitingCollision, fosCompleted, fosFailed, fosCancelled);
  TCollisionResolution = (fcrPrompt, fcrReplace, fcrSkip, fcrRename, fcrCancel);

  TFileOperationWorkerThread = class;

  { TFileOperationTask — data model tracking progress, status, and metrics }
  TFileOperationTask = class
  public
    Id                 : string;
    OpType             : TFileOpType;
    Sources            : TStringList;
    Destination        : string;
    CollisionPolicy    : TCollisionResolution;
    ResolvedCollision  : TCollisionResolution;
    ApplyAllCollision  : Boolean;
    Status             : TFileOpStatus;
    TotalFiles         : Int64;
    FilesProcessed     : Int64;
    TotalBytes         : Int64;
    BytesProcessed     : Int64;
    CurrentFile        : string;
    ConflictSource     : string;
    ConflictTarget     : string;
    SpeedBytesSec      : Float64;
    EtaSeconds         : Int32;
    ErrorMessage       : string;
    StartTime          : UInt64;
    CompletedTime      : UInt64;
    LastSampleTime     : UInt64;
    LastSampleBytes    : Int64;
    SpeedHistory       : array[0..59] of Float64;
    HistoryHead        : Int32;
    HistoryCount       : Int32;
    PeakSpeedBytesSec  : Float64;
    LastSampleSecTick  : UInt64;
    WorkerThread       : TFileOperationWorkerThread;

    constructor Create(const AId: string; AOpType: TFileOpType;
                       const ASources: array of string;
                       const ADestination: string;
                       ACollision: TCollisionResolution = fcrPrompt);
    constructor CreateFromList(const AId: string; AOpType: TFileOpType;
                               ASourcesList: TStringList;
                               const ADestination: string;
                               ACollision: TCollisionResolution = fcrPrompt);
    destructor Destroy(); override;

    function  ProgressFraction(): Float64;
    function  PercentComplete(): Int32;
    procedure PushSpeedSample(ASpeed: Float64);
    procedure GetSpeedHistory(out AHistory: array of Float64; out ACount: Int32);
    function  AverageSpeedBytesSec(): Float64;
    function  FormatSpeed(): string;
    function  FormatAverageSpeed(): string;
    function  FormatPeakSpeed(): string;
    function  FormatElapsedTime(): string;
    function  FormatRemainingTime(): string;
    function  FormatProcessedSize(): string;
    function  FormatCurrentOperation(): string;
    function  RemainingBytes(): Int64;
    function  FormatRemainingBytes(): string;
    function  RemainingItems(): Int64;
    function  FormatRemainingItems(): string;
  end;

  { TFileOperationWorkerThread — asynchronous execution thread }
  TFileOperationWorkerThread = class(TThread)
  private
    FTask               : TFileOperationTask;
    FChunkBuffer        : PChar;
    FChunkSize          : csize_t;
    FPausedEvent        : TEvent;
    FConflictEvent      : TEvent;
    FCancelled          : Boolean;

    procedure ScanSources();
    procedure ScanPath(const APath: string);

    procedure ExecuteCopy();
    procedure ExecuteMove();
    procedure ExecuteDelete();
    procedure ExecuteTrash();

    function  CopySingleFile(const ASrc, ADst: string): Boolean;
    function  CopyDirectoryRecursive(const ASrc, ADst: string): Boolean;
    function  DeletePathRecursive(const APath: string): Boolean;

    function  CheckPauseOrCancel(): Boolean;
    function  HandleCollision(const ASrc, ADst: string; out AFinalDst: string; out ASkip: Boolean): Boolean;
    procedure UpdateSpeedMetrics(ABytesDelta: Int64);
  protected
    procedure Execute(); override;
  public
    constructor Create(ATask: TFileOperationTask);
    destructor Destroy(); override;

    procedure Pause();
    procedure Resume();
    procedure Cancel();
    procedure ResolveConflict(AResolution: TCollisionResolution; AApplyAll: Boolean);

    property Task: TFileOperationTask read FTask;
    property Cancelled: Boolean read FCancelled;
  end;

function FileOpTypeToString(AType: TFileOpType): string;
function StringToFileOpType(const AStr: string): TFileOpType;
function FileOpStatusToString(AStatus: TFileOpStatus): string;
function StringToFileOpStatus(const AStr: string): TFileOpStatus;
function CollisionResolutionToString(ARes: TCollisionResolution): string;
function StringToCollisionResolution(const AStr: string): TCollisionResolution;
function MakeUniqueCollisionPath(const ADestDir, AFileName: string): string;

implementation

const
  CHUNK_BUFFER_SIZE = 4 * 1024 * 1024; // 4 MB chunk size
  O_RDONLY = 0;
  O_WRONLY = 1;
  O_CREAT  = $0040;
  O_TRUNC  = $0200;

function copy_file_range(fd_in: cint; off_in: Pointer; fd_out: cint; off_out: Pointer; len: csize_t; flags: cuint): cssize_t; external 'c' name 'copy_file_range';
function c_open(path: PChar; flags: cint; mode: cuint32): cint; external 'c' name 'open';
function c_read(fd: cint; buf: Pointer; count: csize_t): cssize_t; external 'c' name 'read';
function c_write(fd: cint; buf: Pointer; count: csize_t): cssize_t; external 'c' name 'write';
function c_close(fd: cint): cint; external 'c' name 'close';
function c_unlink(path: PChar): cint; external 'c' name 'unlink';
function c_rmdir(path: PChar): cint; external 'c' name 'rmdir';
function c_rename(oldpath, newpath: PChar): cint; external 'c' name 'rename';
function c_mkdir(path: PChar; mode: cuint32): cint; external 'c' name 'mkdir';
function c_errno_ptr(): Pcint; external 'c' name '__errno_location';

function LastBytePos(const S: string; AB: Byte): Int32;
var
  i: Int32;
begin
  for i := Length(S) - 1 downto 0 do
  begin
    if S[i] = AB then
      Exit(i);
  end;
  Result := -1;
end;

function TrimTrailingSlashes(const S: string): string;
begin
  Result := S;
  while (Length(Result) > 1) and (Result[Length(Result) - 1] = Ord('/')) do
    SetLength(Result, Length(Result) - 1);
end;

function FileOpTypeToString(AType: TFileOpType): string;
begin
  case AType of
    fotCopy  : Result := 'copy';
    fotMove  : Result := 'move';
    fotDelete: Result := 'delete';
    fotTrash : Result := 'trash';
  else
    Result := 'copy';
  end;
end;

function StringToFileOpType(const AStr: string): TFileOpType;
var
  s: string;
begin
  s := LowerCase(Trim(AStr));
  if s = 'move' then
    Result := fotMove
  else if s = 'delete' then
    Result := fotDelete
  else if s = 'trash' then
    Result := fotTrash
  else
    Result := fotCopy;
end;

function FileOpStatusToString(AStatus: TFileOpStatus): string;
begin
  case AStatus of
    fosPending         : Result := 'pending';
    fosScanning        : Result := 'scanning';
    fosRunning         : Result := 'running';
    fosPaused          : Result := 'paused';
    fosWaitingCollision: Result := 'waiting_collision';
    fosCompleted       : Result := 'completed';
    fosFailed          : Result := 'failed';
    fosCancelled       : Result := 'cancelled';
  else
    Result := 'pending';
  end;
end;

function StringToFileOpStatus(const AStr: string): TFileOpStatus;
var
  s: string;
begin
  s := LowerCase(Trim(AStr));
  if s = 'scanning' then
    Result := fosScanning
  else if s = 'running' then
    Result := fosRunning
  else if s = 'paused' then
    Result := fosPaused
  else if s = 'waiting_collision' then
    Result := fosWaitingCollision
  else if s = 'completed' then
    Result := fosCompleted
  else if s = 'failed' then
    Result := fosFailed
  else if s = 'cancelled' then
    Result := fosCancelled
  else
    Result := fosPending;
end;

function CollisionResolutionToString(ARes: TCollisionResolution): string;
begin
  case ARes of
    fcrPrompt : Result := 'prompt';
    fcrReplace: Result := 'replace';
    fcrSkip   : Result := 'skip';
    fcrRename : Result := 'rename';
    fcrCancel : Result := 'cancel';
  else
    Result := 'prompt';
  end;
end;

function StringToCollisionResolution(const AStr: string): TCollisionResolution;
var
  s: string;
begin
  s := LowerCase(Trim(AStr));
  if s = 'replace' then
    Result := fcrReplace
  else if s = 'skip' then
    Result := fcrSkip
  else if s = 'rename' then
    Result := fcrRename
  else if s = 'cancel' then
    Result := fcrCancel
  else
    Result := fcrPrompt;
end;

function MakeUniqueCollisionPath(const ADestDir, AFileName: string): string;
var
  baseName, ext, candidate: string;
  dotPos, counter: Int32;
begin
  dotPos := LastBytePos(AFileName, Ord('.'));
  if (dotPos > 0) and not DirectoryExists(ADestDir + '/' + AFileName) then
  begin
    baseName := Copy(AFileName, 0, dotPos);
    ext := Copy(AFileName, dotPos, Length(AFileName) - dotPos);
  end
  else
  begin
    baseName := AFileName;
    ext := '';
  end;

  candidate := ADestDir + '/' + AFileName;
  if not FileExists(candidate) and not DirectoryExists(candidate) then
    Exit(candidate);

  counter := 1;
  repeat
    if counter = 1 then
      candidate := Format('%s/%s (copy)%s', [ADestDir, baseName, ext])
    else
      candidate := Format('%s/%s (copy %d)%s', [ADestDir, baseName, counter, ext]);
    Inc(counter);
  until not FileExists(candidate) and not DirectoryExists(candidate);

  Result := candidate;
end;

{ TFileOperationTask }

constructor TFileOperationTask.Create(const AId: string; AOpType: TFileOpType;
  const ASources: array of string; const ADestination: string;
  ACollision: TCollisionResolution = fcrPrompt);
var
  i: Int32;
begin
  inherited Create();
  Id := AId;
  OpType := AOpType;
  Sources := TStringList.Create();
  for i := Low(ASources) to High(ASources) do
    if ASources[i] <> '' then
      Sources.Add(ASources[i]);
  Destination := ADestination;
  CollisionPolicy := ACollision;
  ResolvedCollision := fcrPrompt;
  ApplyAllCollision := False;
  Status := fosPending;
  TotalFiles := 0;
  FilesProcessed := 0;
  TotalBytes := 0;
  BytesProcessed := 0;
  CurrentFile := '';
  ConflictSource := '';
  ConflictTarget := '';
  SpeedBytesSec := 0.0;
  EtaSeconds := 0;
  ErrorMessage := '';
  StartTime := 0;
  CompletedTime := 0;
  LastSampleTime := 0;
  LastSampleBytes := 0;
  HistoryHead := 0;
  HistoryCount := 0;
  PeakSpeedBytesSec := 0.0;
  LastSampleSecTick := 0;
  FillByte(SpeedHistory, SizeOf(SpeedHistory), 0);
  WorkerThread := nil;
end;

constructor TFileOperationTask.CreateFromList(const AId: string; AOpType: TFileOpType;
  ASourcesList: TStringList; const ADestination: string;
  ACollision: TCollisionResolution = fcrPrompt);
var
  i: Int32;
begin
  inherited Create();
  Id := AId;
  OpType := AOpType;
  Sources := TStringList.Create();
  if ASourcesList <> nil then
  begin
    for i := 0 to ASourcesList.Count - 1 do
      if ASourcesList[i] <> '' then
        Sources.Add(ASourcesList[i]);
  end;
  Destination := ADestination;
  CollisionPolicy := ACollision;
  ResolvedCollision := fcrPrompt;
  ApplyAllCollision := False;
  Status := fosPending;
  TotalFiles := 0;
  FilesProcessed := 0;
  TotalBytes := 0;
  BytesProcessed := 0;
  CurrentFile := '';
  ConflictSource := '';
  ConflictTarget := '';
  SpeedBytesSec := 0.0;
  EtaSeconds := 0;
  ErrorMessage := '';
  StartTime := 0;
  CompletedTime := 0;
  LastSampleTime := 0;
  LastSampleBytes := 0;
  HistoryHead := 0;
  HistoryCount := 0;
  PeakSpeedBytesSec := 0.0;
  LastSampleSecTick := 0;
  FillByte(SpeedHistory, SizeOf(SpeedHistory), 0);
  WorkerThread := nil;
end;

destructor TFileOperationTask.Destroy();
begin
  if Sources <> nil then
  begin
    Sources.Free();
    Sources := nil;
  end;
  inherited Destroy();
end;

function TFileOperationTask.ProgressFraction(): Float64;
begin
  if Status = fosCompleted then
    Exit(1.0);

  if TotalBytes > 0 then
  begin
    Result := BytesProcessed / TotalBytes;
    if Result > 1.0 then Result := 1.0;
    if Result < 0.0 then Result := 0.0;
  end
  else if TotalFiles > 0 then
  begin
    Result := FilesProcessed / TotalFiles;
    if Result > 1.0 then Result := 1.0;
    if Result < 0.0 then Result := 0.0;
  end
  else
    Result := 0.0;
end;

function TFileOperationTask.PercentComplete(): Int32;
begin
  if Status = fosCompleted then
    Exit(100);

  Result := Round(ProgressFraction() * 100.0);
end;

procedure TFileOperationTask.PushSpeedSample(ASpeed: Float64);
begin
  if ASpeed > PeakSpeedBytesSec then
    PeakSpeedBytesSec := ASpeed;
  SpeedHistory[HistoryHead] := ASpeed;
  HistoryHead := (HistoryHead + 1) mod 60;
  if HistoryCount < 60 then
    Inc(HistoryCount);
end;

procedure TFileOperationTask.GetSpeedHistory(out AHistory: array of Float64; out ACount: Int32);
var
  i, idx, maxLen: Int32;
begin
  maxLen := Length(AHistory);
  if maxLen > HistoryCount then
    maxLen := HistoryCount;
  ACount := maxLen;
  for i := 0 to maxLen - 1 do
  begin
    idx := (HistoryHead - HistoryCount + i + 60) mod 60;
    AHistory[i] := SpeedHistory[idx];
  end;
end;

function TFileOperationTask.AverageSpeedBytesSec(): Float64;
var
  elapsedMs: UInt64;
begin
  if (StartTime = 0) or (BytesProcessed <= 0) then
    Exit(0.0);
  if CompletedTime > StartTime then
    elapsedMs := CompletedTime - StartTime
  else
    elapsedMs := GetTickCount64() - StartTime;
  if elapsedMs > 0 then
    Result := (BytesProcessed * 1000.0) / elapsedMs
  else
    Result := 0.0;
end;

function FormatSpeedVal(ASpeed: Float64): string;
const
  KB = 1024.0;
  MB = 1024.0 * 1024.0;
  GB = 1024.0 * 1024.0 * 1024.0;
begin
  if ASpeed >= GB then
    Result := Format('%.1f GB/s', [ASpeed / GB])
  else if ASpeed >= MB then
    Result := Format('%.1f MB/s', [ASpeed / MB])
  else if ASpeed >= KB then
    Result := Format('%.1f KB/s', [ASpeed / KB])
  else if ASpeed > 0.0 then
    Result := Format('%.0f B/s', [ASpeed])
  else
    Result := '-- MB/s';
end;

function TFileOperationTask.FormatSpeed(): string;
begin
  Result := FormatSpeedVal(SpeedBytesSec);
end;

function TFileOperationTask.FormatAverageSpeed(): string;
begin
  Result := FormatSpeedVal(AverageSpeedBytesSec());
end;

function TFileOperationTask.FormatPeakSpeed(): string;
begin
  Result := FormatSpeedVal(PeakSpeedBytesSec);
end;

function TFileOperationTask.FormatRemainingTime(): string;
var
  mins, secs: Int32;
begin
  if EtaSeconds <= 0 then
    Exit('Calculating time...');
  if EtaSeconds < 60 then
    Exit(Format('%d s remaining', [EtaSeconds]));

  mins := EtaSeconds div 60;
  secs := EtaSeconds mod 60;
  if mins < 60 then
  begin
    if secs > 10 then
      Result := Format('%dm %ds remaining', [mins, secs])
    else
      Result := Format('%dm remaining', [mins]);
  end
  else
    Result := Format('%dh remaining', [mins div 60]);
end;

function TFileOperationTask.FormatProcessedSize(): string;
const
  KB = 1024.0;
  MB = 1024.0 * 1024.0;
  GB = 1024.0 * 1024.0 * 1024.0;
var
  curStr, totStr: string;
begin
  if TotalBytes >= GB then
    totStr := Format('%.1f GB', [TotalBytes / GB])
  else if TotalBytes >= MB then
    totStr := Format('%.1f MB', [TotalBytes / MB])
  else if TotalBytes >= KB then
    totStr := Format('%.1f KB', [TotalBytes / KB])
  else
    totStr := Format('%d B', [TotalBytes]);

  if BytesProcessed >= GB then
    curStr := Format('%.1f GB', [BytesProcessed / GB])
  else if BytesProcessed >= MB then
    curStr := Format('%.1f MB', [BytesProcessed / MB])
  else if BytesProcessed >= KB then
    curStr := Format('%.1f KB', [BytesProcessed / KB])
  else
    curStr := Format('%d B', [BytesProcessed]);

  if TotalFiles > 0 then
    Result := Format('%s of %s (%d/%d)', [curStr, totStr, FilesProcessed, TotalFiles])
  else
    Result := Format('%s of %s', [curStr, totStr]);
end;

function TFileOperationTask.FormatCurrentOperation(): string;
begin
  case OpType of
    fotCopy  : Result := 'Copying files';
    fotMove  : Result := 'Moving files';
    fotDelete: Result := 'Deleting files';
    fotTrash : Result := 'Moving files to trash';
  else
    Result := 'Processing files';
  end;
end;

function TFileOperationTask.FormatElapsedTime(): string;
var
  elapsedSec, m, s, h: Int64;
begin
  if StartTime = 0 then
    Exit('0s');
  if CompletedTime > StartTime then
    elapsedSec := Int64((CompletedTime - StartTime) div 1000)
  else
    elapsedSec := Int64((GetTickCount64() - StartTime) div 1000);

  if elapsedSec < 60 then
    Result := Format('%ds', [elapsedSec])
  else if elapsedSec < 3600 then
  begin
    m := elapsedSec div 60;
    s := elapsedSec mod 60;
    Result := Format('%dm %ds', [m, s]);
  end
  else
  begin
    h := elapsedSec div 3600;
    m := (elapsedSec mod 3600) div 60;
    Result := Format('%dh %dm', [h, m]);
  end;
end;

function TFileOperationTask.RemainingBytes(): Int64;
begin
  Result := TotalBytes - BytesProcessed;
  if Result < 0 then Result := 0;
end;

function TFileOperationTask.FormatRemainingBytes(): string;
const
  KB = 1024.0;
  MB = 1024.0 * 1024.0;
  GB = 1024.0 * 1024.0 * 1024.0;
var
  rem: Int64;
begin
  rem := RemainingBytes();
  if rem >= GB then
    Result := Format('%.1f GB', [rem / GB])
  else if rem >= MB then
    Result := Format('%.1f MB', [rem / MB])
  else if rem >= KB then
    Result := Format('%.1f KB', [rem / KB])
  else
    Result := Format('%d B', [rem]);
end;

function TFileOperationTask.RemainingItems(): Int64;
begin
  Result := TotalFiles - FilesProcessed;
  if Result < 0 then Result := 0;
end;

function TFileOperationTask.FormatRemainingItems(): string;
begin
  Result := Format('%d items', [RemainingItems()]);
end;

{ TFileOperationWorkerThread }

constructor TFileOperationWorkerThread.Create(ATask: TFileOperationTask);
begin
  inherited Create(True); // Create suspended
  FreeOnTerminate := False;
  FTask := ATask;
  FTask.WorkerThread := Self;
  FChunkSize := CHUNK_BUFFER_SIZE;
  FChunkBuffer := GetMem(Int32(FChunkSize));
  FPausedEvent := TEvent.Create(True, True);
  FConflictEvent := TEvent.Create(True, False);
  FCancelled := False;
end;

destructor TFileOperationWorkerThread.Destroy();
begin
  Terminate();
  if FPausedEvent <> nil then FPausedEvent.SetEvent();
  if FConflictEvent <> nil then FConflictEvent.SetEvent();
  WaitFor();
  if FChunkBuffer <> nil then
  begin
    FreeMem(FChunkBuffer);
    FChunkBuffer := nil;
  end;
  if FPausedEvent <> nil then
  begin
    FPausedEvent.Free();
    FPausedEvent := nil;
  end;
  if FConflictEvent <> nil then
  begin
    FConflictEvent.Free();
    FConflictEvent := nil;
  end;
  inherited Destroy();
end;

procedure TFileOperationWorkerThread.Pause();
begin
  FTask.Status := fosPaused;
  FPausedEvent.ResetEvent();
end;

procedure TFileOperationWorkerThread.Resume();
begin
  if FTask.Status = fosPaused then
  begin
    FTask.Status := fosRunning;
    FPausedEvent.SetEvent();
  end;
end;

procedure TFileOperationWorkerThread.Cancel();
begin
  FCancelled := True;
  FTask.Status := fosCancelled;
  FPausedEvent.SetEvent();
  FConflictEvent.SetEvent();
  Terminate();
end;

procedure TFileOperationWorkerThread.ResolveConflict(AResolution: TCollisionResolution; AApplyAll: Boolean);
begin
  FTask.ResolvedCollision := AResolution;
  FTask.ApplyAllCollision := AApplyAll;
  if AResolution = fcrCancel then
  begin
    Cancel();
  end
  else
  begin
    FTask.Status := fosRunning;
    FConflictEvent.SetEvent();
  end;
end;

function TFileOperationWorkerThread.CheckPauseOrCancel(): Boolean;
begin
  Result := False;
  if FCancelled or Terminated then
  begin
    FTask.Status := fosCancelled;
    Exit(True);
  end;

  if FTask.Status = fosPaused then
  begin
    FPausedEvent.WaitFor(INFINITE);
    if FCancelled or Terminated then
    begin
      FTask.Status := fosCancelled;
      Exit(True);
    end;
  end;
end;

procedure TFileOperationWorkerThread.UpdateSpeedMetrics(ABytesDelta: Int64);
var
  nowTick: UInt64;
  elapsedMs: UInt64;
  instSpeed: Float64;
  bytesRemaining: Int64;
begin
  nowTick := GetTickCount64();
  if FTask.LastSampleTime = 0 then
  begin
    FTask.LastSampleTime := nowTick;
    FTask.LastSampleBytes := FTask.BytesProcessed;
    FTask.LastSampleSecTick := nowTick;
    Exit;
  end;

  elapsedMs := nowTick - FTask.LastSampleTime;
  if elapsedMs >= 250 then // update metrics every 250ms
  begin
    instSpeed := ((FTask.BytesProcessed - FTask.LastSampleBytes) * 1000.0) / elapsedMs;
    if FTask.SpeedBytesSec > 0.0 then
      FTask.SpeedBytesSec := (FTask.SpeedBytesSec * 0.7) + (instSpeed * 0.3)
    else
      FTask.SpeedBytesSec := instSpeed;

    FTask.LastSampleTime := nowTick;
    FTask.LastSampleBytes := FTask.BytesProcessed;

    if FTask.SpeedBytesSec > 1024.0 then
    begin
      bytesRemaining := FTask.TotalBytes - FTask.BytesProcessed;
      if bytesRemaining < 0 then bytesRemaining := 0;
      FTask.EtaSeconds := Round(bytesRemaining / FTask.SpeedBytesSec);
    end
    else
      FTask.EtaSeconds := 0;
  end;

  if (FTask.SpeedBytesSec > 0.0) and ((FTask.HistoryCount = 0) or (nowTick - FTask.LastSampleSecTick >= 1000)) then
  begin
    FTask.PushSpeedSample(FTask.SpeedBytesSec);
    FTask.LastSampleSecTick := nowTick;
  end;
end;

procedure TFileOperationWorkerThread.ScanPath(const APath: string);
var
  entries: TList<TDirEntry>;
  entry: TDirEntry;
  i: Int32;
  itemPath: string;
  sz: Int64;
begin
  if CheckPauseOrCancel() then Exit;

  if DirectoryExists(APath) then
  begin
    Inc(FTask.TotalFiles);
    try
      entries := ListDirectory(APath);
    except
      entries := nil;
    end;
    if entries = nil then Exit;

    try
      for i := 0 to entries.Count - 1 do
      begin
        entry := entries[i];
        itemPath := APath + '/' + entry.Name;
        if entry.Kind = fkDirectory then
          ScanPath(itemPath)
        else
        begin
          Inc(FTask.TotalFiles);
          if entry.Size > 0 then
            FTask.TotalBytes := FTask.TotalBytes + entry.Size;
        end;
        if FCancelled or Terminated then Exit;
      end;
    finally
      entries.Free();
    end;
  end
  else if FileExists(APath) then
  begin
    Inc(FTask.TotalFiles);
    sz := FileSize(APath);
    if sz > 0 then
      FTask.TotalBytes := FTask.TotalBytes + sz;
  end;
end;

procedure TFileOperationWorkerThread.ScanSources();
var
  i: Int32;
begin
  FTask.Status := fosScanning;
  FTask.TotalFiles := 0;
  FTask.TotalBytes := 0;
  FTask.FilesProcessed := 0;
  FTask.BytesProcessed := 0;

  for i := 0 to FTask.Sources.Count - 1 do
  begin
    if CheckPauseOrCancel() then Exit;
    ScanPath(FTask.Sources[i]);
  end;
end;

function TFileOperationWorkerThread.HandleCollision(const ASrc, ADst: string;
  out AFinalDst: string; out ASkip: Boolean): Boolean;
var
  res: TCollisionResolution;
begin
  AFinalDst := ADst;
  ASkip := False;
  Result := True;

  if not FileExists(ADst) and not DirectoryExists(ADst) then
    Exit(True);

  // Check if resolution is already determined
  if FTask.ApplyAllCollision and (FTask.ResolvedCollision in [fcrReplace, fcrSkip, fcrRename]) then
    res := FTask.ResolvedCollision
  else if FTask.CollisionPolicy in [fcrReplace, fcrSkip, fcrRename] then
    res := FTask.CollisionPolicy
  else
  begin
    // Prompt needed: pause and signal IPC host
    FTask.ConflictSource := ASrc;
    FTask.ConflictTarget := ADst;
    FConflictEvent.ResetEvent();
    FTask.Status := fosWaitingCollision;
    FConflictEvent.WaitFor(INFINITE);

    if FCancelled or Terminated then
    begin
      FTask.Status := fosCancelled;
      Exit(False);
    end;

    res := FTask.ResolvedCollision;
  end;

  case res of
    fcrReplace:
    begin
      AFinalDst := ADst;
      Result := True;
    end;
    fcrSkip:
    begin
      ASkip := True;
      Result := True;
    end;
    fcrRename:
    begin
      AFinalDst := MakeUniqueCollisionPath(ExtractFilePath(ADst), ExtractFileName(ADst));
      Result := True;
    end;
    fcrCancel:
    begin
      Cancel();
      Result := False;
    end;
  else
    Result := False;
  end;
end;

function TFileOperationWorkerThread.CopySingleFile(const ASrc, ADst: string): Boolean;
var
  srcFd, dstFd: cint;
  srcPerms: Int32;
  srcMtimeMs, sz: Int64;
  bytesRead, bytesWritten: cssize_t;
  cfrRes: cssize_t;
  useCfr: Boolean;
  finalDst: string;
  skipFile: Boolean;
begin
  Result := False;
  if CheckPauseOrCancel() then Exit(False);

  if not HandleCollision(ASrc, ADst, finalDst, skipFile) then
    Exit(False);

  if skipFile then
  begin
    sz := FileSize(ASrc);
    if sz > 0 then
      FTask.BytesProcessed := FTask.BytesProcessed + sz;
    Inc(FTask.FilesProcessed);
    Exit(True);
  end;

  FTask.CurrentFile := ExtractFileName(finalDst);
  srcPerms := GetPermissions(ASrc);
  if srcPerms < 0 then srcPerms := $1A4; // 0644
  srcMtimeMs := GetModifiedMillis(ASrc);

  srcFd := c_open(PChar(ASrc), O_RDONLY, 0);
  if srcFd < 0 then
  begin
    FTask.ErrorMessage := Format('Failed to open source "%s": %d', [ASrc, c_errno_ptr()^]);
    Exit(False);
  end;

  try
    dstFd := c_open(PChar(finalDst), O_WRONLY or O_CREAT or O_TRUNC, cuint32(srcPerms));
    if dstFd < 0 then
    begin
      FTask.ErrorMessage := Format('Failed to create destination "%s": %d', [finalDst, c_errno_ptr()^]);
      Exit(False);
    end;

    try
      useCfr := True;
      while not FCancelled and not Terminated do
      begin
        if CheckPauseOrCancel() then
        begin
          c_unlink(PChar(finalDst)); // Remove partial target
          Exit(False);
        end;

        if useCfr then
        begin
          cfrRes := copy_file_range(srcFd, nil, dstFd, nil, FChunkSize, 0);
          if cfrRes > 0 then
          begin
            FTask.BytesProcessed := FTask.BytesProcessed + Int64(cfrRes);
            UpdateSpeedMetrics(Int64(cfrRes));
            Continue;
          end
          else if cfrRes = 0 then
            Break
          else
            useCfr := False;
        end;

        bytesRead := c_read(srcFd, FChunkBuffer, FChunkSize);
        if bytesRead > 0 then
        begin
          bytesWritten := c_write(dstFd, FChunkBuffer, csize_t(bytesRead));
          if bytesWritten < bytesRead then
          begin
            FTask.ErrorMessage := Format('Write error to "%s": %d', [finalDst, c_errno_ptr()^]);
            c_unlink(PChar(finalDst));
            Exit(False);
          end;
          FTask.BytesProcessed := FTask.BytesProcessed + Int64(bytesWritten);
          UpdateSpeedMetrics(Int64(bytesWritten));
        end
        else if bytesRead = 0 then
          Break
        else
        begin
          FTask.ErrorMessage := Format('Read error from "%s": %d', [ASrc, c_errno_ptr()^]);
          c_unlink(PChar(finalDst));
          Exit(False);
        end;
      end;

      if FCancelled or Terminated then
      begin
        c_unlink(PChar(finalDst));
        Exit(False);
      end;

      Result := True;
    finally
      c_close(dstFd);
    end;
  finally
    c_close(srcFd);
  end;

  if Result then
  begin
    try
      SetPermissions(finalDst, srcPerms);
      if srcMtimeMs >= 0 then
        SetModifiedMillis(finalDst, srcMtimeMs);
    except
    end;
    Inc(FTask.FilesProcessed);
  end;
end;

function TFileOperationWorkerThread.CopyDirectoryRecursive(const ASrc, ADst: string): Boolean;
var
  entries: TList<TDirEntry>;
  entry: TDirEntry;
  i: Int32;
  srcItem, dstItem: string;
  dirPerms: Int32;
begin
  Result := False;
  if CheckPauseOrCancel() then Exit(False);

  dirPerms := GetPermissions(ASrc);
  if dirPerms < 0 then
    dirPerms := $1ED; // 0755

  if not DirectoryExists(ADst) then
  begin
    if c_mkdir(PChar(ADst), cuint32(dirPerms)) <> 0 then
    begin
      if not DirectoryExists(ADst) then
      begin
        FTask.ErrorMessage := Format('Failed to create directory "%s"', [ADst]);
        Exit(False);
      end;
    end;
  end;

  Inc(FTask.FilesProcessed);

  try
    entries := ListDirectory(ASrc);
  except
    entries := nil;
  end;
  if entries <> nil then
  begin
    try
      for i := 0 to entries.Count - 1 do
      begin
        entry := entries[i];
        srcItem := ASrc + '/' + entry.Name;
        dstItem := ADst + '/' + entry.Name;

        if entry.Kind = fkDirectory then
        begin
          if not CopyDirectoryRecursive(srcItem, dstItem) then
            Exit(False);
        end
        else
        begin
          if not CopySingleFile(srcItem, dstItem) then
            Exit(False);
        end;

        if FCancelled or Terminated then Exit(False);
      end;
    finally
      entries.Free();
    end;
  end;

  Result := True;
end;

function TFileOperationWorkerThread.DeletePathRecursive(const APath: string): Boolean;
var
  entries: TList<TDirEntry>;
  i: Int32;
  subPath: string;
begin
  Result := False;
  if CheckPauseOrCancel() then Exit(False);

  FTask.CurrentFile := ExtractFileName(APath);
  if DirectoryExists(APath) then
  begin
    try
      entries := ListDirectory(APath);
    except
      entries := nil;
    end;
    if entries <> nil then
    begin
      try
        for i := 0 to entries.Count - 1 do
        begin
          subPath := APath + '/' + entries[i].Name;
          DeletePathRecursive(subPath);
          if FCancelled or Terminated then Exit(False);
        end;
      finally
        entries.Free();
      end;
    end;
    Result := (c_rmdir(PChar(APath)) = 0) or not DirectoryExists(APath);
    if Result then Inc(FTask.FilesProcessed);
  end
  else if FileExists(APath) then
  begin
    Result := (c_unlink(PChar(APath)) = 0) or not FileExists(APath);
    if Result then Inc(FTask.FilesProcessed);
  end;
end;

procedure TFileOperationWorkerThread.ExecuteCopy();
var
  i: Int32;
  src, baseName, targetDest, srcDir, cleanDst: string;
begin
  for i := 0 to FTask.Sources.Count - 1 do
  begin
    if CheckPauseOrCancel() then Exit;
    src := FTask.Sources[i];
    baseName := ExtractFileName(src);

    srcDir := TrimTrailingSlashes(ExtractFilePath(src));
    cleanDst := TrimTrailingSlashes(FTask.Destination);

    // If copying into the same folder, auto-generate unique copy name
    if (srcDir = cleanDst) or (src = cleanDst + '/' + baseName) then
      targetDest := MakeUniqueCollisionPath(cleanDst, baseName)
    else
      targetDest := cleanDst + '/' + baseName;

    if DirectoryExists(src) then
    begin
      if not CopyDirectoryRecursive(src, targetDest) then
      begin
        if FTask.ErrorMessage = '' then
          FTask.ErrorMessage := Format('Failed to copy directory "%s"', [src]);
        Exit;
      end;
    end
    else if FileExists(src) then
    begin
      if not CopySingleFile(src, targetDest) then
      begin
        if FTask.ErrorMessage = '' then
          FTask.ErrorMessage := Format('Failed to copy file "%s"', [src]);
        Exit;
      end;
    end
    else
    begin
      FTask.ErrorMessage := Format('Source not found: "%s"', [src]);
      Exit;
    end;
  end;
end;

procedure TFileOperationWorkerThread.ExecuteMove();
var
  i: Int32;
  src, baseName, targetDest, finalDst, srcDir, cleanDst: string;
  skipFile: Boolean;
begin
  for i := 0 to FTask.Sources.Count - 1 do
  begin
    if CheckPauseOrCancel() then Exit;
    src := FTask.Sources[i];
    baseName := ExtractFileName(src);

    srcDir := TrimTrailingSlashes(ExtractFilePath(src));
    cleanDst := TrimTrailingSlashes(FTask.Destination);

    targetDest := cleanDst + '/' + baseName;

    // Moving a file to itself in the same directory is a successful no-op
    if (src = targetDest) or ((srcDir = cleanDst) and (baseName = ExtractFileName(targetDest))) then
    begin
      Inc(FTask.FilesProcessed);
      Continue;
    end;

    if not HandleCollision(src, targetDest, finalDst, skipFile) then
      Exit;

    if skipFile then
    begin
      Inc(FTask.FilesProcessed);
      Continue;
    end;

    FTask.CurrentFile := ExtractFileName(finalDst);

    // Fast-path: try atomic rename on same filesystem
    if c_rename(PChar(src), PChar(finalDst)) = 0 then
    begin
      Inc(FTask.FilesProcessed);
      Continue;
    end;

    // Cross-filesystem move: copy then delete source
    if DirectoryExists(src) then
    begin
      if not CopyDirectoryRecursive(src, finalDst) then Exit;
      DeletePathRecursive(src);
    end
    else if FileExists(src) then
    begin
      if not CopySingleFile(src, finalDst) then Exit;
      c_unlink(PChar(src));
    end;
  end;
end;

procedure TFileOperationWorkerThread.ExecuteDelete();
var
  i: Int32;
begin
  for i := 0 to FTask.Sources.Count - 1 do
  begin
    if CheckPauseOrCancel() then Exit;
    DeletePathRecursive(FTask.Sources[i]);
  end;
end;

procedure TFileOperationWorkerThread.ExecuteTrash();
var
  i: Int32;
  src, fileName, baseName, ext, destFile, infoFile: string;
  filesDir, infoDir: string;
  dotPos, counter: Int32;
  infoContent, dtStr: string;
begin
  filesDir := GetEnvironmentVariable('HOME') + '/.local/share/Trash/files';
  infoDir := GetEnvironmentVariable('HOME') + '/.local/share/Trash/info';
  ForceDirectories(filesDir);
  ForceDirectories(infoDir);

  for i := 0 to FTask.Sources.Count - 1 do
  begin
    if CheckPauseOrCancel() then Exit;
    src := FTask.Sources[i];
    if not FileExists(src) and not DirectoryExists(src) then Continue;

    fileName := ExtractFileName(src);
    dotPos := LastBytePos(fileName, Ord('.'));
    if (dotPos > 0) and not DirectoryExists(src) then
    begin
      baseName := Copy(fileName, 0, dotPos);
      ext := Copy(fileName, dotPos, Length(fileName) - dotPos);
    end
    else
    begin
      baseName := fileName;
      ext := '';
    end;

    destFile := filesDir + '/' + fileName;
    infoFile := infoDir + '/' + fileName + '.trashinfo';
    counter := 1;
    while FileExists(destFile) or DirectoryExists(destFile) or FileExists(infoFile) do
    begin
      destFile := Format('%s/%s.%d%s', [filesDir, baseName, counter, ext]);
      infoFile := Format('%s/%s.%d%s.trashinfo', [infoDir, baseName, counter, ext]);
      Inc(counter);
    end;

    FTask.CurrentFile := fileName;

    // Try fast-path rename into trash
    if c_rename(PChar(src), PChar(destFile)) <> 0 then
    begin
      // Cross-filesystem move into trash
      if DirectoryExists(src) then
      begin
        if not CopyDirectoryRecursive(src, destFile) then Exit;
        DeletePathRecursive(src);
      end
      else
      begin
        if not CopySingleFile(src, destFile) then Exit;
        c_unlink(PChar(src));
      end;
    end;

    // Write FreeDesktop .trashinfo
    dtStr := InstantNow().ToLocalDateTime(SystemOffset()).ToString();
    infoContent := '[Trash Info]' + LineEnding +
                   'Path=' + src + LineEnding +
                   'DeletionDate=' + dtStr + LineEnding;
    FtWriteTextFile(infoFile, infoContent);

    Inc(FTask.FilesProcessed);
  end;
end;

procedure TFileOperationWorkerThread.Execute();
begin
  FTask.StartTime := GetTickCount64();
  FTask.LastSampleTime := FTask.StartTime;
  FTask.LastSampleBytes := 0;
  FTask.LastSampleSecTick := FTask.StartTime;

  try
    ScanSources();
    if FCancelled or Terminated then
    begin
      FTask.Status := fosCancelled;
      Exit;
    end;

    FTask.Status := fosRunning;
    case FTask.OpType of
      fotCopy  : ExecuteCopy();
      fotMove  : ExecuteMove();
      fotDelete: ExecuteDelete();
      fotTrash : ExecuteTrash();
    end;

    if FCancelled or Terminated then
      FTask.Status := fosCancelled
    else if FTask.ErrorMessage <> '' then
      FTask.Status := fosFailed
    else
    begin
      FTask.Status := fosCompleted;
      FTask.BytesProcessed := FTask.TotalBytes;
      FTask.FilesProcessed := FTask.TotalFiles;
      FTask.CurrentFile := 'Operation completed';
      FTask.CompletedTime := GetTickCount64();
      if FTask.SpeedBytesSec <= 0.0 then
        FTask.SpeedBytesSec := FTask.AverageSpeedBytesSec();
      if FTask.HistoryCount = 0 then
        FTask.PushSpeedSample(FTask.SpeedBytesSec);
    end;
  except
    on E: Exception do
    begin
      FTask.Status := fosFailed;
      FTask.ErrorMessage := E.Message;
    end;
  end;
  FTask.CompletedTime := GetTickCount64();
end;

end.
