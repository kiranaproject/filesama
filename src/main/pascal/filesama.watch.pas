// filesama.watch.pas — Linux inotify directory watcher with refcounting and burst debouncing
// Copyright (c) 2026 Dio Affriza — SPDX-License-Identifier: MPL-2.0

unit FileSama.Watch;

interface

uses
  Classes, SysUtils, Floria.DynLib, Floria.Toolkit.Types;

type
  TWatchPathArray = array of string;

  TWatchEntry = record
    Path           : string;
    Wd             : cint;
    RefCount       : Int32;
    PendingRefresh : Boolean;
    FirstEventTick : UInt64;
    LastEventTick  : UInt64;
  end;

  { TDirectoryWatcher — non-blocking refcounted inotify directory watcher }
  TDirectoryWatcher = class
  private
    FInotifyFd : cint;
    FEntries   : array of TWatchEntry;

    function  NormalizePath(const APath: string): string;
    function  FindEntryByPath(const APath: string): Int32;
    function  FindEntryByWd(AWd: cint): Int32;
    procedure DrainEvents(ANowMs: UInt64);
  public
    constructor Create();
    destructor Destroy(); override;

    procedure AddWatch(const APath: string);
    procedure RemoveWatch(const APath: string);
    procedure Clear();

    function  Poll(ADebounceMs: UInt64 = 150): TWatchPathArray;
    function  HasPendingForPath(const APath: string): Boolean;
    function  ActiveWatchCount(): Int32;
    function  GetRefCount(const APath: string): Int32;

    property InotifyFd: cint read FInotifyFd;
  end;

implementation

const
  IN_NONBLOCK    = $00000800;
  IN_CLOEXEC     = $00080000;

  IN_MODIFY      = $00000002;
  IN_ATTRIB      = $00000004;
  IN_CLOSE_WRITE = $00000008;
  IN_MOVED_FROM  = $00000040;
  IN_MOVED_TO    = $00000080;
  IN_CREATE      = $00000100;
  IN_DELETE      = $00000200;
  IN_DELETE_SELF = $00000400;
  IN_MOVE_SELF   = $00000800;
  IN_Q_OVERFLOW  = $00004000;

  WATCH_EVENT_MASK = cuint32(
    IN_CREATE or IN_DELETE or IN_MOVED_FROM or IN_MOVED_TO or
    IN_MODIFY or IN_CLOSE_WRITE or IN_ATTRIB or IN_DELETE_SELF or IN_MOVE_SELF
  );

type
  TInotifyEvent = packed record
    wd     : cint;
    mask   : cuint32;
    cookie : cuint32;
    len    : cuint32;
  end;
  PInotifyEvent = ^TInotifyEvent;

function inotify_init1(flags: cint): cint; external 'c' name 'inotify_init1';
function inotify_add_watch(fd: cint; pathname: PChar; mask: cuint32): cint; external 'c' name 'inotify_add_watch';
function inotify_rm_watch(fd: cint; wd: cint): cint; external 'c' name 'inotify_rm_watch';
function c_read(fd: cint; buf: Pointer; count: csize_t): cssize_t; external 'c' name 'read';
function c_close(fd: cint): cint; external 'c' name 'close';

constructor TDirectoryWatcher.Create();
begin
  inherited Create();
  SetLength(FEntries, 0);
  FInotifyFd := inotify_init1(IN_NONBLOCK or IN_CLOEXEC);
end;

destructor TDirectoryWatcher.Destroy();
begin
  Clear();
  if FInotifyFd >= 0 then
  begin
    c_close(FInotifyFd);
    FInotifyFd := -1;
  end;
  inherited Destroy();
end;

function TDirectoryWatcher.NormalizePath(const APath: string): string;
begin
  Result := APath;
  while (Length(Result) > 1) and (Result[Length(Result) - 1] = Ord('/')) do
    SetLength(Result, Length(Result) - 1);
end;

function TDirectoryWatcher.FindEntryByPath(const APath: string): Int32;
var
  norm: string;
  i: Int32;
begin
  norm := NormalizePath(APath);
  for i := 0 to High(FEntries) do
  begin
    if FEntries[i].Path = norm then
      Exit(i);
  end;
  Result := -1;
end;

function TDirectoryWatcher.FindEntryByWd(AWd: cint): Int32;
var
  i: Int32;
begin
  for i := 0 to High(FEntries) do
  begin
    if FEntries[i].Wd = AWd then
      Exit(i);
  end;
  Result := -1;
end;

procedure TDirectoryWatcher.AddWatch(const APath: string);
var
  norm: string;
  idx: Int32;
  wd: cint;
begin
  if FInotifyFd < 0 then Exit;
  norm := NormalizePath(APath);
  if (norm = '') or not DirectoryExists(norm) then Exit;

  idx := FindEntryByPath(norm);
  if idx >= 0 then
  begin
    Inc(FEntries[idx].RefCount);
    Exit;
  end;

  wd := inotify_add_watch(FInotifyFd, PChar(norm), WATCH_EVENT_MASK);
  if wd < 0 then Exit;

  idx := Length(FEntries);
  SetLength(FEntries, idx + 1);
  FEntries[idx].Path := norm;
  FEntries[idx].Wd := wd;
  FEntries[idx].RefCount := 1;
  FEntries[idx].PendingRefresh := False;
  FEntries[idx].FirstEventTick := 0;
  FEntries[idx].LastEventTick := 0;
end;

procedure TDirectoryWatcher.RemoveWatch(const APath: string);
var
  idx, lastIdx: Int32;
begin
  idx := FindEntryByPath(APath);
  if idx < 0 then Exit;

  Dec(FEntries[idx].RefCount);
  if FEntries[idx].RefCount > 0 then Exit;

  if (FInotifyFd >= 0) and (FEntries[idx].Wd >= 0) then
    inotify_rm_watch(FInotifyFd, FEntries[idx].Wd);

  lastIdx := High(FEntries);
  if idx < lastIdx then
    FEntries[idx] := FEntries[lastIdx];
  SetLength(FEntries, lastIdx);
end;

procedure TDirectoryWatcher.Clear();
var
  i: Int32;
begin
  if FInotifyFd >= 0 then
  begin
    for i := 0 to High(FEntries) do
    begin
      if FEntries[i].Wd >= 0 then
        inotify_rm_watch(FInotifyFd, FEntries[i].Wd);
    end;
  end;
  SetLength(FEntries, 0);
end;

procedure TDirectoryWatcher.DrainEvents(ANowMs: UInt64);
var
  buf: array[0..8191] of Byte;
  nRead, offset: Int64;
  ev: PInotifyEvent;
  idx, j: Int32;
begin
  if FInotifyFd < 0 then Exit;

  while True do
  begin
    nRead := c_read(FInotifyFd, @buf[0], SizeOf(buf));
    if nRead <= 0 then Break;

    offset := 0;
    while offset + SizeOf(TInotifyEvent) <= nRead do
    begin
      ev := PInotifyEvent(@buf[offset]);

      if (ev^.mask and IN_Q_OVERFLOW) <> 0 then
      begin
        for j := 0 to High(FEntries) do
        begin
          FEntries[j].PendingRefresh := True;
          if FEntries[j].FirstEventTick = 0 then
            FEntries[j].FirstEventTick := ANowMs;
          FEntries[j].LastEventTick := ANowMs;
        end;
      end
      else
      begin
        idx := FindEntryByWd(ev^.wd);
        if idx >= 0 then
        begin
          FEntries[idx].PendingRefresh := True;
          if FEntries[idx].FirstEventTick = 0 then
            FEntries[idx].FirstEventTick := ANowMs;
          FEntries[idx].LastEventTick := ANowMs;
        end;
      end;

      Inc(offset, SizeOf(TInotifyEvent) + Int64(ev^.len));
    end;
  end;
end;

function TDirectoryWatcher.Poll(ADebounceMs: UInt64): TWatchPathArray;
var
  nowMs: UInt64;
  i, outLen: Int32;
begin
  SetLength(Result, 0);
  if FInotifyFd < 0 then Exit;

  nowMs := GetTickCount64();
  DrainEvents(nowMs);

  for i := 0 to High(FEntries) do
  begin
    if FEntries[i].PendingRefresh then
    begin
      if (nowMs - FEntries[i].LastEventTick >= ADebounceMs) or
         ((FEntries[i].FirstEventTick > 0) and (nowMs - FEntries[i].FirstEventTick >= ADebounceMs * 4)) then
      begin
        outLen := Length(Result);
        SetLength(Result, outLen + 1);
        Result[outLen] := FEntries[i].Path;

        FEntries[i].PendingRefresh := False;
        FEntries[i].FirstEventTick := 0;
        FEntries[i].LastEventTick := 0;
      end;
    end;
  end;
end;

function TDirectoryWatcher.HasPendingForPath(const APath: string): Boolean;
var
  idx: Int32;
begin
  DrainEvents(GetTickCount64());
  idx := FindEntryByPath(APath);
  Result := (idx >= 0) and FEntries[idx].PendingRefresh;
end;

function TDirectoryWatcher.ActiveWatchCount(): Int32;
begin
  Result := Length(FEntries);
end;

function TDirectoryWatcher.GetRefCount(const APath: string): Int32;
var
  idx: Int32;
begin
  idx := FindEntryByPath(APath);
  if idx >= 0 then
    Result := FEntries[idx].RefCount
  else
    Result := 0;
end;

end.
