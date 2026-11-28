// filesama.ops.engine.test.pas — unit and integration tests for background file operations engine
// Copyright (c) 2026 Dio Affriza — SPDX-License-Identifier: MPL-2.0

unit FileSama.Ops.Engine.Test;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpcunit, testregistry, BaseUnix,
  FileSama.Ops.Engine, FileSama.Operations;

type
  TFileOpsEngineTest = class(TTestCase)
  private
    FBaseDir: string;
    FSrcDir : string;
    FDstDir : string;

    procedure CreateSyntheticFile(const APath: string; ASizeBytes: Int64);
    procedure DeleteTree(const ADir: string);
    function  GetFileSize(const APath: string): Int64;
    function  ReadFileContent(const APath: string): string;
  protected
    procedure SetUp(); override;
    procedure TearDown(); override;
  published
    procedure TestCopySingleFile();
    procedure TestCopyDirectoryRecursive();
    procedure TestMoveDirectory();
    procedure TestPauseAndResume();
    procedure TestCancelCleansPartialFile();
    procedure TestCollisionReplace();
    procedure TestCollisionSkip();
    procedure TestCollisionRename();
    procedure TestTrashItemOperation();
    procedure TestCopySameDirectoryDuplicate();
    procedure TestSpeedHistoryAndMetrics();
    procedure TestOperationsDialogSpeedGraphAndToggle();
  end;

implementation

procedure TFileOpsEngineTest.CreateSyntheticFile(const APath: string; ASizeBytes: Int64);
var
  fs: TFileStream;
  buf: array[0..4095] of Byte;
  remaining, toWrite: Int64;
  i: Integer;
begin
  for i := 0 to High(buf) do
    buf[i] := Byte((i + 37) and $FF);

  fs := TFileStream.Create(APath, fmCreate);
  try
    remaining := ASizeBytes;
    while remaining > 0 do
    begin
      if remaining > SizeOf(buf) then
        toWrite := SizeOf(buf)
      else
        toWrite := remaining;
      fs.WriteBuffer(buf[0], toWrite);
      Dec(remaining, toWrite);
    end;
  finally
    fs.Free();
  end;
end;

procedure TFileOpsEngineTest.DeleteTree(const ADir: string);
var
  rec: TSearchRec;
  item: string;
begin
  // Strict safety check: never delete outside /tmp/filesama_ops_test_
  if (ADir = '') or (Pos('/tmp/filesama_ops_test_', ADir) <> 1) then Exit;

  if FindFirst(ADir + '/*', faAnyFile, rec) = 0 then
  begin
    try
      repeat
        if (rec.Name = '.') or (rec.Name = '..') then Continue;
        item := ADir + '/' + rec.Name;
        if (rec.Attr and faDirectory) <> 0 then
          DeleteTree(item)
        else
          fpUnlink(PChar(item));
      until FindNext(rec) <> 0;
    finally
      FindClose(rec);
    end;
  end;
  fpRmdir(PChar(ADir));
end;

function TFileOpsEngineTest.GetFileSize(const APath: string): Int64;
var
  rec: TSearchRec;
begin
  Result := -1;
  if FindFirst(APath, faAnyFile, rec) = 0 then
  begin
    Result := rec.Size;
    FindClose(rec);
  end;
end;

function TFileOpsEngineTest.ReadFileContent(const APath: string): string;
var
  sl: TStringList;
begin
  sl := TStringList.Create();
  try
    if FileExists(APath) then
      sl.LoadFromFile(APath);
    Result := sl.Text;
  finally
    sl.Free();
  end;
end;

procedure TFileOpsEngineTest.SetUp();
begin
  inherited SetUp();
  // Safe isolated sandbox strictly in /tmp/filesama_ops_test_*
  FBaseDir := Format('/tmp/filesama_ops_test_%d_%d', [fpGetPID(), GetTickCount64()]);
  FSrcDir := FBaseDir + '/src';
  FDstDir := FBaseDir + '/dst';

  ForceDirectories(FSrcDir);
  ForceDirectories(FDstDir);
end;

procedure TFileOpsEngineTest.TearDown();
begin
  if (FBaseDir <> '') and (Pos('/tmp/filesama_ops_test_', FBaseDir) = 1) then
    DeleteTree(FBaseDir);
  inherited TearDown();
end;

procedure TFileOpsEngineTest.TestCopySingleFile();
var
  srcFile, dstFile: string;
  task: TFileOperationTask;
  worker: TFileOperationWorkerThread;
  const FILE_SIZE = 1048576; // 1 MB
begin
  srcFile := FSrcDir + '/sample.bin';
  dstFile := FDstDir + '/sample.bin';
  CreateSyntheticFile(srcFile, FILE_SIZE);

  task := TFileOperationTask.Create('job-copy-single', fotCopy, [srcFile], FDstDir, fcrPrompt);
  worker := TFileOperationWorkerThread.Create(task);
  try
    worker.Start();
    worker.WaitFor();

    AssertEquals('Task status should be completed', 'completed', FileOpStatusToString(task.Status));
    AssertTrue('Destination file should exist', FileExists(dstFile));
    AssertEquals('Destination file size should match source', Int64(FILE_SIZE), GetFileSize(dstFile));
    AssertEquals('Task total files should be 1', Int64(1), task.TotalFiles);
    AssertEquals('Task files processed should be 1', Int64(1), task.FilesProcessed);
    AssertEquals('Bytes processed should match size', Int64(FILE_SIZE), task.BytesProcessed);
  finally
    worker.Free();
    task.Free();
  end;
end;

procedure TFileOpsEngineTest.TestCopyDirectoryRecursive();
var
  subDir1, subDir2: string;
  task: TFileOperationTask;
  worker: TFileOperationWorkerThread;
begin
  subDir1 := FSrcDir + '/folder_a';
  subDir2 := subDir1 + '/folder_b';
  ForceDirectories(subDir2);

  CreateSyntheticFile(FSrcDir + '/root_file.bin', 65536);
  CreateSyntheticFile(subDir1 + '/sub_file1.bin', 131072);
  CreateSyntheticFile(subDir2 + '/sub_file2.bin', 262144);

  task := TFileOperationTask.Create('job-copy-rec', fotCopy, [FSrcDir], FDstDir, fcrPrompt);
  worker := TFileOperationWorkerThread.Create(task);
  try
    worker.Start();
    worker.WaitFor();

    AssertEquals('Task status should be completed', 'completed', FileOpStatusToString(task.Status));
    AssertTrue('Target root file exists', FileExists(FDstDir + '/src/root_file.bin'));
    AssertTrue('Target sub file 1 exists', FileExists(FDstDir + '/src/folder_a/sub_file1.bin'));
    AssertTrue('Target sub file 2 exists', FileExists(FDstDir + '/src/folder_a/folder_b/sub_file2.bin'));
    AssertEquals('Sub file 2 size matches', Int64(262144), GetFileSize(FDstDir + '/src/folder_a/folder_b/sub_file2.bin'));
  finally
    worker.Free();
    task.Free();
  end;
end;

procedure TFileOpsEngineTest.TestMoveDirectory();
var
  moveSrc, moveDst: string;
  task: TFileOperationTask;
  worker: TFileOperationWorkerThread;
begin
  moveSrc := FSrcDir + '/to_move';
  ForceDirectories(moveSrc);
  CreateSyntheticFile(moveSrc + '/data.bin', 100000);

  task := TFileOperationTask.Create('job-move', fotMove, [moveSrc], FDstDir, fcrPrompt);
  worker := TFileOperationWorkerThread.Create(task);
  try
    worker.Start();
    worker.WaitFor();

    moveDst := FDstDir + '/to_move/data.bin';
    AssertEquals('Task status should be completed', 'completed', FileOpStatusToString(task.Status));
    AssertTrue('Destination moved file should exist', FileExists(moveDst));
    AssertFalse('Source directory should no longer exist', DirectoryExists(moveSrc));
  finally
    worker.Free();
    task.Free();
  end;
end;

procedure TFileOpsEngineTest.TestPauseAndResume();
var
  srcFile, dstFile: string;
  task: TFileOperationTask;
  worker: TFileOperationWorkerThread;
  const BIG_SIZE = 15728640; // 15 MB
begin
  srcFile := FSrcDir + '/bigfile.bin';
  dstFile := FDstDir + '/bigfile.bin';
  CreateSyntheticFile(srcFile, BIG_SIZE);

  task := TFileOperationTask.Create('job-pause-resume', fotCopy, [srcFile], FDstDir, fcrPrompt);
  worker := TFileOperationWorkerThread.Create(task);
  try
    worker.Start();
    // Allow thread to begin copying
    Sleep(5);
    worker.Pause();
    AssertEquals('Task status should be paused', 'paused', FileOpStatusToString(task.Status));

    // Resume thread
    worker.Resume();
    worker.WaitFor();

    AssertEquals('Task status should be completed after resume', 'completed', FileOpStatusToString(task.Status));
    AssertTrue('Destination file should exist', FileExists(dstFile));
    AssertEquals('Destination file size matches', Int64(BIG_SIZE), GetFileSize(dstFile));
  finally
    worker.Free();
    task.Free();
  end;
end;

procedure TFileOpsEngineTest.TestCancelCleansPartialFile();
var
  srcFile, dstFile: string;
  task: TFileOperationTask;
  worker: TFileOperationWorkerThread;
  const BIG_SIZE = 31457280; // 30 MB
begin
  srcFile := FSrcDir + '/to_cancel.bin';
  dstFile := FDstDir + '/to_cancel.bin';
  CreateSyntheticFile(srcFile, BIG_SIZE);

  task := TFileOperationTask.Create('job-cancel', fotCopy, [srcFile], FDstDir, fcrPrompt);
  worker := TFileOperationWorkerThread.Create(task);
  try
    worker.Start();
    // Allow start
    Sleep(2);
    worker.Cancel();
    worker.WaitFor();

    AssertEquals('Task status should be cancelled', 'cancelled', FileOpStatusToString(task.Status));
    AssertFalse('Partial destination file should be cleaned up on cancel', FileExists(dstFile));
  finally
    worker.Free();
    task.Free();
  end;
end;

procedure TFileOpsEngineTest.TestCollisionReplace();
var
  srcFile, dstFile: string;
  task: TFileOperationTask;
  worker: TFileOperationWorkerThread;
  sl: TStringList;
begin
  srcFile := FSrcDir + '/target.txt';
  dstFile := FDstDir + '/target.txt';

  sl := TStringList.Create();
  try
    sl.Text := 'NEW CONTENT FROM SOURCE';
    sl.SaveToFile(srcFile);

    sl.Text := 'OLD ORIGINAL DESTINATION CONTENT';
    sl.SaveToFile(dstFile);
  finally
    sl.Free();
  end;

  task := TFileOperationTask.Create('job-replace', fotCopy, [srcFile], FDstDir, fcrReplace);
  worker := TFileOperationWorkerThread.Create(task);
  try
    worker.Start();
    worker.WaitFor();

    AssertEquals('Status should be completed', 'completed', FileOpStatusToString(task.Status));
    AssertEquals('Destination should have new replaced content',
                 'NEW CONTENT FROM SOURCE' + LineEnding,
                 ReadFileContent(dstFile));
  finally
    worker.Free();
    task.Free();
  end;
end;

procedure TFileOpsEngineTest.TestCollisionSkip();
var
  srcFile, dstFile: string;
  task: TFileOperationTask;
  worker: TFileOperationWorkerThread;
  sl: TStringList;
begin
  srcFile := FSrcDir + '/target.txt';
  dstFile := FDstDir + '/target.txt';

  sl := TStringList.Create();
  try
    sl.Text := 'NEW CONTENT FROM SOURCE';
    sl.SaveToFile(srcFile);

    sl.Text := 'OLD ORIGINAL DESTINATION CONTENT';
    sl.SaveToFile(dstFile);
  finally
    sl.Free();
  end;

  task := TFileOperationTask.Create('job-skip', fotCopy, [srcFile], FDstDir, fcrSkip);
  worker := TFileOperationWorkerThread.Create(task);
  try
    worker.Start();
    worker.WaitFor();

    AssertEquals('Status should be completed', 'completed', FileOpStatusToString(task.Status));
    AssertEquals('Destination should keep old content without change',
                 'OLD ORIGINAL DESTINATION CONTENT' + LineEnding,
                 ReadFileContent(dstFile));
  finally
    worker.Free();
    task.Free();
  end;
end;

procedure TFileOpsEngineTest.TestCollisionRename();
var
  srcFile, dstFile, renamedFile: string;
  task: TFileOperationTask;
  worker: TFileOperationWorkerThread;
  sl: TStringList;
begin
  srcFile := FSrcDir + '/report.txt';
  dstFile := FDstDir + '/report.txt';
  renamedFile := FDstDir + '/report (copy).txt';

  sl := TStringList.Create();
  try
    sl.Text := 'SECOND REPORT CONTENT';
    sl.SaveToFile(srcFile);

    sl.Text := 'FIRST REPORT CONTENT';
    sl.SaveToFile(dstFile);
  finally
    sl.Free();
  end;

  task := TFileOperationTask.Create('job-rename', fotCopy, [srcFile], FDstDir, fcrRename);
  worker := TFileOperationWorkerThread.Create(task);
  try
    worker.Start();
    worker.WaitFor();

    AssertEquals('Status should be completed', 'completed', FileOpStatusToString(task.Status));
    AssertTrue('Original destination still exists', FileExists(dstFile));
    AssertTrue('Renamed destination (copy) exists', FileExists(renamedFile));
    AssertEquals('Renamed file has second report content',
                 'SECOND REPORT CONTENT' + LineEnding,
                 ReadFileContent(renamedFile));
  finally
    worker.Free();
    task.Free();
  end;
end;

procedure TFileOpsEngineTest.TestTrashItemOperation();
var
  srcFile: string;
  task: TFileOperationTask;
  worker: TFileOperationWorkerThread;
begin
  srcFile := FSrcDir + '/throwaway.txt';
  CreateSyntheticFile(srcFile, 512);

  task := TFileOperationTask.Create('job-trash', fotTrash, [srcFile], '', fcrPrompt);
  worker := TFileOperationWorkerThread.Create(task);
  try
    worker.Start();
    worker.WaitFor();

    AssertEquals('Status should be completed', 'completed', FileOpStatusToString(task.Status));
    AssertFalse('Source file should be moved away from src directory', FileExists(srcFile));
  finally
    worker.Free();
    task.Free();
  end;
end;

procedure TFileOpsEngineTest.TestCopySameDirectoryDuplicate();
var
  srcFile, dupFile: string;
  task: TFileOperationTask;
  worker: TFileOperationWorkerThread;
  const FILE_SIZE = 4096;
begin
  srcFile := FSrcDir + '/my_doc.txt';
  dupFile := FSrcDir + '/my_doc (copy).txt';
  CreateSyntheticFile(srcFile, FILE_SIZE);

  task := TFileOperationTask.Create('job-same-dir-dup', fotCopy, [srcFile], FSrcDir, fcrPrompt);
  worker := TFileOperationWorkerThread.Create(task);
  try
    worker.Start();
    worker.WaitFor();

    AssertEquals('Status should be completed', 'completed', FileOpStatusToString(task.Status));
    AssertTrue('Original file should still exist', FileExists(srcFile));
    AssertTrue('Duplicate file should exist in same directory', FileExists(dupFile));
    AssertEquals('Duplicate size matches', Int64(FILE_SIZE), GetFileSize(dupFile));
  finally
    worker.Free();
    task.Free();
  end;
end;

procedure TFileOpsEngineTest.TestSpeedHistoryAndMetrics();
var
  task: TFileOperationTask;
  history: array[0..59] of Double;
  count, i: Integer;
begin
  task := TFileOperationTask.Create('job-metrics-test', fotCopy, [], FDstDir, fcrPrompt);
  try
    AssertEquals('Initial history count is 0', 0, task.HistoryCount);
    AssertEquals('Initial peak speed is 0.0', 0.0, task.PeakSpeedBytesSec);

    // Push 65 speed samples: 1.0 to 65.0
    for i := 1 to 65 do
      task.PushSpeedSample(Double(i * 1024 * 1024)); // 1 MB/s to 65 MB/s

    AssertEquals('History count capped at 60', 60, task.HistoryCount);
    AssertEquals('Peak speed matches max pushed', Double(65 * 1024 * 1024), task.PeakSpeedBytesSec);
    AssertEquals('Peak speed formatted correctly', '65.0 MB/s', task.FormatPeakSpeed());

    // Read history ring buffer in chronological order
    task.GetSpeedHistory(history, count);
    AssertEquals('Retrieved history count is 60', 60, count);
    AssertEquals('Oldest sample is 6 MB/s', Double(6 * 1024 * 1024), history[0]);
    AssertEquals('Newest sample is 65 MB/s', Double(65 * 1024 * 1024), history[59]);

    // Metric formatting tests
    task.TotalFiles := 10;
    task.FilesProcessed := 4;
    AssertEquals('Remaining items matches', Int64(6), task.RemainingItems());
    AssertEquals('Remaining items string formatted', '6 items', task.FormatRemainingItems());

    task.TotalBytes := 20 * 1024 * 1024;
    task.BytesProcessed := 15 * 1024 * 1024;
    AssertEquals('Remaining bytes matches', Int64(5 * 1024 * 1024), task.RemainingBytes());
    AssertEquals('Remaining bytes string formatted', '5.0 MB', task.FormatRemainingBytes());

    // Elapsed time calculation
    task.StartTime := 100000;
    task.CompletedTime := 100000 + 125000; // 125 seconds = 2m 5s
    AssertEquals('Elapsed time formatted', '2m 5s', task.FormatElapsedTime());
  finally
    task.Free();
  end;
end;

procedure TFileOpsEngineTest.TestOperationsDialogSpeedGraphAndToggle();
var
  dlg: TFileOperationsDialog;
  task: TFileOperationTask;
  tasksList: TFPList;
begin
  dlg := TFileOperationsDialog.Create();
  try
    AssertFalse('Details should be initially collapsed', dlg.DetailsExpanded);
    AssertTrue('CardDetails container resolved', dlg.CardDetails <> nil);
    AssertFalse('CardDetails should be initially hidden', dlg.CardDetails.Visible);
    AssertEquals('Initial dialog height should be 380', 380, dlg.Height);

    // Expand details
    dlg.HandleToggleDetails(nil);
    AssertTrue('Details should be expanded after toggle', dlg.DetailsExpanded);
    AssertTrue('CardDetails should be visible when expanded', dlg.CardDetails.Visible);
    AssertEquals('Expanded dialog height should be 548', 548, dlg.Height);

    // Provide a task and update dialog
    task := TFileOperationTask.Create('job-test-dlg', fotCopy, [], FDstDir, fcrPrompt);
    tasksList := TFPList.Create();
    try
      task.Status := fosRunning;
      task.TotalFiles := 5;
      task.FilesProcessed := 2;
      task.TotalBytes := 10485760;
      task.BytesProcessed := 4194304;
      task.PushSpeedSample(1048576.0); // 1 MB/s
      tasksList.Add(task);

      dlg.UpdateFromTasks(tasksList);
      AssertEquals('Primary task assigned', 'job-test-dlg', dlg.PrimaryTask.Id);
    finally
      tasksList.Free();
      task.Free();
    end;

    // Collapse details back
    dlg.HandleToggleDetails(nil);
    AssertFalse('Details should be collapsed after second toggle', dlg.DetailsExpanded);
    AssertFalse('CardDetails should be hidden after collapse', dlg.CardDetails.Visible);
    AssertEquals('Collapsed dialog height should return to 380', 380, dlg.Height);
  finally
    dlg.Free();
  end;
end;

initialization
  RegisterTest(TFileOpsEngineTest);

end.
