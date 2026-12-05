// filesama.watch.test.pas — tests for TDirectoryWatcher Linux inotify wrapper
// Copyright (c) 2026 Dio Affriza — SPDX-License-Identifier: MPL-2.0

unit FileSama.Watch.Test;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpcunit, testregistry,
  FileSama.Watch, FileSama.Ops;

type
  TDirectoryWatcherTest = class(TTestCase)
  private
    FTestDir: string;
    procedure CreateDummyFile(const APath, AContent: string);
  protected
    procedure SetUp(); override;
    procedure TearDown(); override;
  published
    procedure TestWatchRefCountAndRemove();
    procedure TestInotifyBurstDebounceAndPolling();
  end;

implementation

procedure TDirectoryWatcherTest.CreateDummyFile(const APath, AContent: string);
var
  fs: TFileStream;
begin
  fs := TFileStream.Create(APath, fmCreate);
  try
    if Length(AContent) > 0 then
      fs.WriteBuffer(AContent[1], Length(AContent));
  finally
    fs.Free();
  end;
end;

procedure TDirectoryWatcherTest.SetUp();
begin
  inherited SetUp();
  FTestDir := '/tmp/filesama_watch_test_' + IntToStr(GetProcessID()) + '_' + IntToStr(Random(100000));
  ForceDirectories(FTestDir + '/dir_a');
  ForceDirectories(FTestDir + '/dir_b');
end;

procedure TDirectoryWatcherTest.TearDown();
begin
  DeletePermanently(FTestDir);
  inherited TearDown();
end;

procedure TDirectoryWatcherTest.TestWatchRefCountAndRemove();
var
  w: TDirectoryWatcher;
  dirA, dirB: string;
begin
  dirA := FTestDir + '/dir_a';
  dirB := FTestDir + '/dir_b';

  w := TDirectoryWatcher.Create();
  try
    AssertTrue('inotify fd initialized', w.InotifyFd >= 0);
    w.AddWatch(dirA);
    w.AddWatch(dirA + '/'); // Same path refcounted
    w.AddWatch(dirB);
    AssertEquals('2 unique watched directories', 2, w.ActiveWatchCount());
    AssertEquals('dirA refcount is 2', 2, w.GetRefCount(dirA));

    w.RemoveWatch(dirA);
    AssertEquals('Still 2 watches after first remove on refcount 2', 2, w.ActiveWatchCount());
    AssertEquals('dirA refcount decremented to 1', 1, w.GetRefCount(dirA));

    w.RemoveWatch(dirA);
    AssertEquals('1 watch remaining after second remove', 1, w.ActiveWatchCount());
    AssertEquals('dirA refcount is 0', 0, w.GetRefCount(dirA));

    w.Clear();
    AssertEquals('0 watches after clear', 0, w.ActiveWatchCount());
  finally
    w.Free();
  end;
end;

procedure TDirectoryWatcherTest.TestInotifyBurstDebounceAndPolling();
var
  w: TDirectoryWatcher;
  dirA: string;
  res: TWatchPathArray;
  i: Integer;
begin
  dirA := FTestDir + '/dir_a';
  w := TDirectoryWatcher.Create();
  try
    w.AddWatch(dirA);
    // Burst write 3 files quickly
    for i := 1 to 3 do
      CreateDummyFile(dirA + '/f' + IntToStr(i) + '.txt', 'hello');

    AssertTrue('Event is marked pending immediately', w.HasPendingForPath(dirA));

    // Before debounce interval elapses (~150ms), Poll(150) should hold burst
    res := w.Poll(150);
    AssertEquals('Coalescing holds events before 150ms', 0, Length(res));

    Sleep(180);
    res := w.Poll(150);
    AssertEquals('One coalesced path returned after debounce', 1, Length(res));
    AssertEquals('Returned path matches dirA', dirA, res[0]);
    AssertFalse('Pending flag cleared after emission', w.HasPendingForPath(dirA));
  finally
    w.Free();
  end;
end;

initialization
  RegisterTest(TDirectoryWatcherTest);

end.
