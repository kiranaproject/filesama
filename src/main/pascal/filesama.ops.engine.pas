// filesama.ops.engine.pas — background thread worker engine for file operations
// Copyright (c) 2026 Dio Affriza — SPDX-License-Identifier: MPL-2.0

unit FileSama.Ops.Engine;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, StrUtils, BaseUnix, ctypes;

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
    SpeedBytesSec      : Double;
    EtaSeconds         : Integer;
    ErrorMessage       : string;
    StartTime          : QWord;
    CompletedTime      : QWord;
    LastSampleTime     : QWord;
    LastSampleBytes    : Int64;
    SpeedHistory       : array[0..59] of Double;
    HistoryHead        : Integer;
    HistoryCount       : Integer;
    PeakSpeedBytesSec  : Double;
    LastSampleSecTick  : QWord;
    WorkerThread       : TFileOperationWorkerThread;

    constructor Create(const AId: string; AOpType: TFileOpType;
                       const ASources: array of string;
                       const ADestination: string;
                       ACollision: TCollisionResolution = fcrPrompt); overload;
    constructor Create(const AId: string; AOpType: TFileOpType;
                       ASourcesList: TStrings;
                       const ADestination: string;
                       ACollision: TCollisionResolution = fcrPrompt); overload;
    destructor Destroy(); override;

    function  ProgressFraction(): Double;
    function  PercentComplete(): Integer;
    procedure PushSpeedSample(ASpeed: Double);
    procedure GetSpeedHistory(out AHistory: array of Double; out ACount: Integer);
    function  AverageSpeedBytesSec(): Double;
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
    FPausedEvent        : PRTLEvent;
    FConflictEvent      : PRTLEvent;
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

function copy_file_range(fd_in: cint; off_in: Pointer; fd_out: cint; off_out: Pointer; len: csize_t; flags: cuint): PtrInt; cdecl; external 'c' name 'copy_file_range';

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
  dotPos, counter: Integer;
begin
  dotPos := RPos('.', AFileName);
  if (dotPos > 1) and not DirectoryExists(ADestDir + '/' + AFileName) then
  begin
    baseName := Copy(AFileName, 1, dotPos - 1);
    ext := Copy(AFileName, dotPos, MaxInt);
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
  i: Integer;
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
  FillChar(SpeedHistory, SizeOf(SpeedHistory), 0);
  WorkerThread := nil;
end;

constructor TFileOperationTask.Create(const AId: string; AOpType: TFileOpType;
  ASourcesList: TStrings; const ADestination: string;
  ACollision: TCollisionResolution = fcrPrompt);
var
  i: Integer;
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
  FillChar(SpeedHistory, SizeOf(SpeedHistory), 0);
  WorkerThread := nil;
end;

destructor TFileOperationTask.Destroy();
begin
  if Sources <> nil then
    FreeAndNil(Sources);
  inherited Destroy();
end;

function TFileOperationTask.ProgressFraction(): Double;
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

function TFileOperationTask.PercentComplete(): Integer;
begin
  if Status = fosCompleted then
    Exit(100);

  Result := Round(ProgressFraction() * 100.0);
end;

procedure TFileOperationTask.PushSpeedSample(ASpeed: Double);
begin
  if ASpeed > PeakSpeedBytesSec then
    PeakSpeedBytesSec := ASpeed;
  SpeedHistory[HistoryHead] := ASpeed;
  HistoryHead := (HistoryHead + 1) mod 60;
  if HistoryCount < 60 then
    Inc(HistoryCount);
end;

procedure TFileOperationTask.GetSpeedHistory(out AHistory: array of Double; out ACount: Integer);
var
  i, idx, maxLen: Integer;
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

function TFileOperationTask.AverageSpeedBytesSec(): Double;
var
  elapsedMs: QWord;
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

function FormatSpeedVal(ASpeed: Double): string;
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
  mins, secs: Integer;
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
    elapsedSec := (CompletedTime - StartTime) div 1000
  else
    elapsedSec := (GetTickCount64() - StartTime) div 1000;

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
  GetMem(FChunkBuffer, FChunkSize);
  FPausedEvent := RTLEventCreate();
  FConflictEvent := RTLEventCreate();
  FCancelled := False;
end;

destructor TFileOperationWorkerThread.Destroy();
begin
  if FChunkBuffer <> nil then
  begin
    FreeMem(FChunkBuffer, FChunkSize);
    FChunkBuffer := nil;
  end;
  if FPausedEvent <> nil then
  begin
    RTLEventDestroy(FPausedEvent);
    FPausedEvent := nil;
  end;
  if FConflictEvent <> nil then
  begin
    RTLEventDestroy(FConflictEvent);
    FConflictEvent := nil;
  end;
  inherited Destroy();
end;

procedure TFileOperationWorkerThread.Pause();
begin
  FTask.Status := fosPaused;
  RTLEventResetEvent(FPausedEvent);
end;

procedure TFileOperationWorkerThread.Resume();
begin
  if FTask.Status = fosPaused then
  begin
    FTask.Status := fosRunning;
    RTLEventSetEvent(FPausedEvent);
  end;
end;

procedure TFileOperationWorkerThread.Cancel();
begin
  FCancelled := True;
  FTask.Status := fosCancelled;
  RTLEventSetEvent(FPausedEvent);
  RTLEventSetEvent(FConflictEvent);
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
    RTLEventSetEvent(FConflictEvent);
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
    RTLEventWaitFor(FPausedEvent);
    if FCancelled or Terminated then
    begin
      FTask.Status := fosCancelled;
      Exit(True);
    end;
  end;
end;

procedure TFileOperationWorkerThread.UpdateSpeedMetrics(ABytesDelta: Int64);
var
  nowTick: QWord;
  elapsedMs: QWord;
  instSpeed: Double;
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

  // Hourly/second circular throughput buffer: push sample every 1000ms or on first measurement
  if (FTask.SpeedBytesSec > 0.0) and ((FTask.HistoryCount = 0) or (nowTick - FTask.LastSampleSecTick >= 1000)) then
  begin
    FTask.PushSpeedSample(FTask.SpeedBytesSec);
    FTask.LastSampleSecTick := nowTick;
  end;
end;

procedure TFileOperationWorkerThread.ScanPath(const APath: string);
var
  rec: TSearchRec;
  itemPath: string;
begin
  if CheckPauseOrCancel() then Exit;

  if DirectoryExists(APath) then
  begin
    Inc(FTask.TotalFiles);
    if FindFirst(APath + '/*', faAnyFile, rec) = 0 then
    begin
      try
        repeat
          if (rec.Name = '.') or (rec.Name = '..') then Continue;
          itemPath := APath + '/' + rec.Name;
          ScanPath(itemPath);
          if FCancelled or Terminated then Exit;
        until FindNext(rec) <> 0;
      finally
        FindClose(rec);
      end;
    end;
  end
  else if FileExists(APath) then
  begin
    Inc(FTask.TotalFiles);
    if FindFirst(APath, faAnyFile, rec) = 0 then
    begin
      try
        FTask.TotalBytes := FTask.TotalBytes + rec.Size;
      finally
        FindClose(rec);
      end;
    end;
  end;
end;

procedure TFileOperationWorkerThread.ScanSources();
var
  i: Integer;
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
    FTask.Status := fosWaitingCollision;
    RTLEventResetEvent(FConflictEvent);
    RTLEventWaitFor(FConflictEvent);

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
  srcStat: BaseUnix.Stat;
  ub: TUtimBuf;
  bytesRead, bytesWritten: TSsize;
  cfrRes: PtrInt;
  useCfr: Boolean;
  finalDst: string;
  skipFile: Boolean;
  curFileBytes: Int64;
begin
  Result := False;
  if CheckPauseOrCancel() then Exit(False);

  if not HandleCollision(ASrc, ADst, finalDst, skipFile) then
    Exit(False);

  if skipFile then
  begin
    // Account for skipped file
    if fpStat(PChar(ASrc), srcStat) = 0 then
      FTask.BytesProcessed := FTask.BytesProcessed + srcStat.st_size;
    Inc(FTask.FilesProcessed);
    Exit(True);
  end;

  FTask.CurrentFile := ExtractFileName(finalDst);
  srcFd := fpOpen(PChar(ASrc), O_RDONLY);
  if srcFd < 0 then
  begin
    FTask.ErrorMessage := Format('Failed to open source "%s": %d', [ASrc, fpGetErrno()]);
    Exit(False);
  end;

  try
    if fpFStat(srcFd, srcStat) <> 0 then
    begin
      FTask.ErrorMessage := Format('Failed to stat source "%s"', [ASrc]);
      Exit(False);
    end;

    curFileBytes := srcStat.st_size;
    dstFd := fpOpen(PChar(finalDst), O_WRONLY or O_CREAT or O_TRUNC, srcStat.st_mode);
    if dstFd < 0 then
    begin
      FTask.ErrorMessage := Format('Failed to create destination "%s": %d', [finalDst, fpGetErrno()]);
      Exit(False);
    end;

    try
      useCfr := True;
      while not FCancelled and not Terminated do
      begin
        if CheckPauseOrCancel() then
        begin
          fpUnlink(PChar(finalDst)); // Remove partial target
          Exit(False);
        end;

        if useCfr then
        begin
          cfrRes := copy_file_range(srcFd, nil, dstFd, nil, FChunkSize, 0);
          if cfrRes > 0 then
          begin
            FTask.BytesProcessed := FTask.BytesProcessed + cfrRes;
            UpdateSpeedMetrics(cfrRes);
            Continue;
          end
          else if cfrRes = 0 then
          begin
            // EOF reached via copy_file_range
            Break;
          end
          else
          begin
            // Fallback to fpRead / fpWrite
            useCfr := False;
          end;
        end;

        bytesRead := fpRead(srcFd, FChunkBuffer^, FChunkSize);
        if bytesRead > 0 then
        begin
          bytesWritten := fpWrite(dstFd, FChunkBuffer^, bytesRead);
          if bytesWritten < bytesRead then
          begin
            FTask.ErrorMessage := Format('Write error to "%s": %d', [finalDst, fpGetErrno()]);
            fpUnlink(PChar(finalDst));
            Exit(False);
          end;
          FTask.BytesProcessed := FTask.BytesProcessed + bytesWritten;
          UpdateSpeedMetrics(bytesWritten);
        end
        else if bytesRead = 0 then
        begin
          // EOF reached
          Break;
        end
        else
        begin
          FTask.ErrorMessage := Format('Read error from "%s": %d', [ASrc, fpGetErrno()]);
          fpUnlink(PChar(finalDst));
          Exit(False);
        end;
      end;

      if FCancelled or Terminated then
      begin
        fpUnlink(PChar(finalDst));
        Exit(False);
      end;

      // Preserve file mode and timestamps
      fpChmod(PChar(finalDst), srcStat.st_mode);
      ub.actime := srcStat.st_atime;
      ub.modtime := srcStat.st_mtime;
      fpUtime(PChar(finalDst), @ub);

      Inc(FTask.FilesProcessed);
      Result := True;
    finally
      fpClose(dstFd);
    end;
  finally
    fpClose(srcFd);
  end;
end;

function TFileOperationWorkerThread.CopyDirectoryRecursive(const ASrc, ADst: string): Boolean;
var
  rec: TSearchRec;
  srcItem, dstItem: string;
  srcStat: BaseUnix.Stat;
begin
  Result := False;
  if CheckPauseOrCancel() then Exit(False);

  if fpStat(PChar(ASrc), srcStat) <> 0 then
    srcStat.st_mode := &0755;

  if not DirectoryExists(ADst) then
  begin
    if fpMkdir(PChar(ADst), srcStat.st_mode) <> 0 then
    begin
      if not DirectoryExists(ADst) then
      begin
        FTask.ErrorMessage := Format('Failed to create directory "%s"', [ADst]);
        Exit(False);
      end;
    end;
  end;

  Inc(FTask.FilesProcessed);

  if FindFirst(ASrc + '/*', faAnyFile, rec) = 0 then
  begin
    try
      repeat
        if (rec.Name = '.') or (rec.Name = '..') then Continue;
        srcItem := ASrc + '/' + rec.Name;
        dstItem := ADst + '/' + rec.Name;

        if (rec.Attr and faDirectory) <> 0 then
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
      until FindNext(rec) <> 0;
    finally
      FindClose(rec);
    end;
  end;

  Result := True;
end;

function TFileOperationWorkerThread.DeletePathRecursive(const APath: string): Boolean;
var
  rec: TSearchRec;
  subPath: string;
begin
  Result := False;
  if CheckPauseOrCancel() then Exit(False);

  FTask.CurrentFile := ExtractFileName(APath);
  if DirectoryExists(APath) then
  begin
    if FindFirst(APath + '/*', faAnyFile, rec) = 0 then
    begin
      try
        repeat
          if (rec.Name = '.') or (rec.Name = '..') then Continue;
          subPath := APath + '/' + rec.Name;
          DeletePathRecursive(subPath);
          if FCancelled or Terminated then Exit(False);
        until FindNext(rec) <> 0;
      finally
        FindClose(rec);
      end;
    end;
    Result := (fpRmdir(PChar(APath)) = 0) or not DirectoryExists(APath);
    if Result then Inc(FTask.FilesProcessed);
  end
  else if FileExists(APath) then
  begin
    Result := (fpUnlink(PChar(APath)) = 0) or not FileExists(APath);
    if Result then Inc(FTask.FilesProcessed);
  end;
end;

procedure TFileOperationWorkerThread.ExecuteCopy();
var
  i: Integer;
  src, baseName, targetDest, srcDir, cleanDst: string;
begin
  for i := 0 to FTask.Sources.Count - 1 do
  begin
    if CheckPauseOrCancel() then Exit;
    src := FTask.Sources[i];
    baseName := ExtractFileName(src);

    srcDir := ExtractFilePath(src);
    while (Length(srcDir) > 1) and (srcDir[Length(srcDir)] = '/') do
      SetLength(srcDir, Length(srcDir) - 1);

    cleanDst := FTask.Destination;
    while (Length(cleanDst) > 1) and (cleanDst[Length(cleanDst)] = '/') do
      SetLength(cleanDst, Length(cleanDst) - 1);

    // If copying into the same folder, auto-generate unique copy name (Windows Explorer behavior)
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
  i: Integer;
  src, baseName, targetDest, finalDst, srcDir, cleanDst: string;
  skipFile: Boolean;
begin
  for i := 0 to FTask.Sources.Count - 1 do
  begin
    if CheckPauseOrCancel() then Exit;
    src := FTask.Sources[i];
    baseName := ExtractFileName(src);

    srcDir := ExtractFilePath(src);
    while (Length(srcDir) > 1) and (srcDir[Length(srcDir)] = '/') do
      SetLength(srcDir, Length(srcDir) - 1);

    cleanDst := FTask.Destination;
    while (Length(cleanDst) > 1) and (cleanDst[Length(cleanDst)] = '/') do
      SetLength(cleanDst, Length(cleanDst) - 1);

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
    if fpRename(PChar(src), PChar(finalDst)) = 0 then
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
      fpUnlink(PChar(src));
    end;
  end;
end;

procedure TFileOperationWorkerThread.ExecuteDelete();
var
  i: Integer;
begin
  for i := 0 to FTask.Sources.Count - 1 do
  begin
    if CheckPauseOrCancel() then Exit;
    DeletePathRecursive(FTask.Sources[i]);
  end;
end;

procedure TFileOperationWorkerThread.ExecuteTrash();
var
  i: Integer;
  src, fileName, baseName, ext, destFile, infoFile: string;
  filesDir, infoDir: string;
  dotPos, counter: Integer;
  infoList: TStringList;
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
    dotPos := RPos('.', fileName);
    if (dotPos > 1) and not DirectoryExists(src) then
    begin
      baseName := Copy(fileName, 1, dotPos - 1);
      ext := Copy(fileName, dotPos, MaxInt);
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
    if fpRename(PChar(src), PChar(destFile)) <> 0 then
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
        fpUnlink(PChar(src));
      end;
    end;

    // Write FreeDesktop .trashinfo
    infoList := TStringList.Create();
    try
      infoList.Add('[Trash Info]');
      infoList.Add('Path=' + src);
      infoList.Add('DeletionDate=' + FormatDateTime('yyyy-mm-dd"T"hh:nn:ss', Now));
      infoList.SaveToFile(infoFile);
    finally
      infoList.Free();
    end;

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
