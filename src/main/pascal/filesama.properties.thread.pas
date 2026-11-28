// filesama.properties.thread.pas — asynchronous recursive directory size and item counter
// Copyright (c) 2026 Dio Affriza — SPDX-License-Identifier: MPL-2.0

unit FileSama.Properties.Thread;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, BaseUnix;

type
  TDirectorySizeProgressCallback = procedure(Sender: TObject; ATotalBytes, AFileCount, ADirCount: Int64; AIsFinished: Boolean) of object;

  TDirectorySizeThread = class(TThread)
  private
    FPaths         : array of string;
    FTotalBytes    : Int64;
    FFileCount     : Int64;
    FDirCount      : Int64;
    FLastSyncTime  : QWord;
    FOnProgress    : TDirectorySizeProgressCallback;
    FIsFinished    : Boolean;

    procedure TraverseDirectory(const ADir: string);
    procedure DoProgress();
  protected
    procedure Execute(); override;
  public
    constructor Create(const APath: string; AOnProgress: TDirectorySizeProgressCallback); reintroduce; overload;
    constructor Create(const APaths: array of string; AOnProgress: TDirectorySizeProgressCallback); reintroduce; overload;
    destructor Destroy(); override;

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
  SetLength(FPaths, 1);
  FPaths[0] := APath;
  FOnProgress := AOnProgress;
  FTotalBytes := 0;
  FFileCount := 0;
  FDirCount := 0;
  FIsFinished := False;
  FLastSyncTime := 0;
  Start();
end;

constructor TDirectorySizeThread.Create(const APaths: array of string; AOnProgress: TDirectorySizeProgressCallback);
var
  i: Integer;
begin
  inherited Create(True); // Suspended
  FreeOnTerminate := False;
  SetLength(FPaths, Length(APaths));
  for i := 0 to High(APaths) do
    FPaths[i] := APaths[i];
  FOnProgress := AOnProgress;
  FTotalBytes := 0;
  FFileCount := 0;
  FDirCount := 0;
  FIsFinished := False;
  FLastSyncTime := 0;
  Start();
end;

destructor TDirectorySizeThread.Destroy();
begin
  Terminate();
  WaitFor();
  SetLength(FPaths, 0);
  inherited Destroy();
end;

procedure TDirectorySizeThread.DoProgress();
begin
  if Assigned(FOnProgress) then
    FOnProgress(Self, FTotalBytes, FFileCount, FDirCount, FIsFinished);
end;

procedure TDirectorySizeThread.TraverseDirectory(const ADir: string);
var
  sr: TSearchRec;
  pat, fullChild: string;
  st: stat;
  isLink: Boolean;
  nowTick: QWord;
begin
  if Terminated then Exit;

  pat := IncludeTrailingPathDelimiter(ADir) + '*';
  if FindFirst(pat, faAnyFile or faHidden, sr) = 0 then
  begin
    try
      repeat
        if Terminated then Break;
        if (sr.Name = '.') or (sr.Name = '..') then
          Continue;

        fullChild := IncludeTrailingPathDelimiter(ADir) + sr.Name;
        isLink := ((sr.Attr and faSymLink) <> 0);

        if not isLink and (fpLstat(PChar(fullChild), st) = 0) and fpS_ISLNK(st.st_mode) then
          isLink := True;

        if isLink then
        begin
          // Count symlink as file, do not follow recursively
          Inc(FFileCount);
          if fpLstat(PChar(fullChild), st) = 0 then
            Inc(FTotalBytes, st.st_size);
        end
        else if (sr.Attr and faDirectory) <> 0 then
        begin
          Inc(FDirCount);
          TraverseDirectory(fullChild);
        end
        else
        begin
          Inc(FFileCount);
          Inc(FTotalBytes, sr.Size);
        end;

        nowTick := GetTickCount64();
        if (nowTick - FLastSyncTime) >= 100 then
        begin
          FLastSyncTime := nowTick;
          Synchronize(@DoProgress);
        end;

      until FindNext(sr) <> 0;
    finally
      FindClose(sr);
    end;
  end;
end;

procedure TDirectorySizeThread.Execute();
var
  i: Integer;
  st: stat;
  p: string;
begin
  FLastSyncTime := GetTickCount64();

  for i := 0 to High(FPaths) do
  begin
    if Terminated then Break;
    p := FPaths[i];
    if p = '' then Continue;

    if fpLstat(PChar(p), st) = 0 then
    begin
      if fpS_ISDIR(st.st_mode) then
      begin
        if Length(FPaths) > 1 then
          Inc(FDirCount);
        TraverseDirectory(p);
      end
      else
      begin
        Inc(FFileCount);
        Inc(FTotalBytes, st.st_size);
      end;
    end
    else if DirectoryExists(p) then
    begin
      if Length(FPaths) > 1 then
        Inc(FDirCount);
      TraverseDirectory(p);
    end
    else if FileExists(p) then
    begin
      Inc(FFileCount);
    end;
  end;

  FIsFinished := True;
  if not Terminated then
    Synchronize(@DoProgress);
end;

end.
