// filesama.properties.test.pas — comprehensive unit tests for file properties dialog, sizing thread, and XDG mime
// Copyright (c) 2026 Dio Affriza — SPDX-License-Identifier: MPL-2.0

unit FileSama.Properties.Test;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, BaseUnix, fpcunit, testregistry,
  ftpas, ftpas.api, ftpas.types, ftpas.app, ftpas.widget, ftpas.controls,
  ftpas.window, ftpas.layouts, ftpas.views,
  FileSama.Model, FileSama.Properties, FileSama.Properties.Thread, FileSama.Mime;

type
  TFilePropertiesDialogTest = class(TTestCase)
  private
    FTestDir  : string;
    FTestFile : string;
    FModel    : TDirectoryModel;
  protected
    procedure SetUp(); override;
    procedure TearDown(); override;
  published
    procedure TestPropertiesDialogCreationFromFileItem();
    procedure TestPropertiesDialogCreationFromDirectoryPath();
    procedure TestPropertiesDialogMultiSelection();
    procedure TestOctalAndAccessDropdownSync();
    procedure TestDirectorySizeThreadCalculation();
    procedure TestMimeAndDesktopAppDiscovery();
    procedure TestPermissionApplyAndRename();
    procedure TestPropertiesDialogButtonsAndShortcuts();
    procedure TestPropertiesDialogCenterOnWindow();
  end;

implementation

procedure TFilePropertiesDialogTest.SetUp();
begin
  if not FtIsLibLoaded() then
  begin
    if not FtLoadLib() then
      Fail('Could not load libft.so');
  end;

  try
    FtApp().Initialize();
  except
    on E: Exception do
      Fail('FtApp.Initialize failed: ' + E.Message);
  end;

  FTestDir := '/tmp/filesama_prop_test_' + IntToStr(GetProcessID());
  CreateDir(FTestDir);
  CreateDir(FTestDir + '/subfolder');

  FTestFile := FTestDir + '/sample_doc.txt';
  with TFileStream.Create(FTestFile, fmCreate) do
  try
    WriteBuffer('Antigravity Floria Test Content', 31);
  finally
    Free();
  end;

  // Set known permissions: 0644 (rw-r--r--)
  fpChmod(PChar(FTestFile), &0644);

  FModel := TDirectoryModel.Create();
  FModel.ScanDirectory(FTestDir);
end;

procedure TFilePropertiesDialogTest.TearDown();
begin
  if FModel <> nil then
    FreeAndNil(FModel);

  DeleteFile(FTestFile);
  RemoveDir(FTestDir + '/subfolder');
  RemoveDir(FTestDir);
end;

procedure TFilePropertiesDialogTest.TestPropertiesDialogCreationFromFileItem();
var
  item: TFileItem;
  dlg: TFilePropertiesDialog;
  i: Integer;
begin
  item := nil;
  for i := 0 to FModel.Count - 1 do
  begin
    if FModel.Items[i].Name = 'sample_doc.txt' then
    begin
      item := FModel.Items[i];
      Break;
    end;
  end;
  AssertNotNull('Test file item must be found in directory model', item);

  dlg := TFilePropertiesDialog.Create(item);
  try
    AssertNotNull('Dialog instance must be created', dlg);
    AssertNotNull('Notebook must be resolved from FTML', dlg.Notebook);
    AssertNotNull('imgIcon must be resolved from FTML', dlg.ImgIcon);
    AssertNotNull('txtName must be resolved from FTML', dlg.TxtName);
    AssertNotNull('lblType must be resolved from FTML', dlg.LblType);
    AssertNotNull('lblPath must be resolved from FTML', dlg.LblPath);
    AssertNotNull('lblSize must be resolved from FTML', dlg.LblSize);
    AssertNotNull('lblFreeSpace must be resolved from FTML', dlg.LblFreeSpace);
    AssertNotNull('lblModified must be resolved from FTML', dlg.LblModified);
    AssertNotNull('lblAccessed must be resolved from FTML', dlg.LblAccessed);
    AssertNotNull('lblOwner must be resolved from FTML', dlg.LblOwner);
    AssertNotNull('lblGroup must be resolved from FTML', dlg.LblGroup);
    AssertNotNull('cmbOwnerAccess must be resolved from FTML', dlg.CmbOwnerAccess);
    AssertNotNull('cmbGroupAccess must be resolved from FTML', dlg.CmbGroupAccess);
    AssertNotNull('cmbOthersAccess must be resolved from FTML', dlg.CmbOthersAccess);
    AssertNotNull('chkExecutable must be resolved from FTML', dlg.ChkExecutable);
    AssertNotNull('txtOctalMode must be resolved from FTML', dlg.TxtOctalMode);
    AssertNotNull('tblApps must be resolved from FTML', dlg.TblApps);
    AssertNotNull('btnCancel must be resolved from FTML', dlg.BtnCancel);
    AssertNotNull('btnApply must be resolved from FTML', dlg.BtnApply);
    AssertNotNull('btnOk must be resolved from FTML', dlg.BtnOk);

    AssertEquals('txtName should display file name', 'sample_doc.txt', dlg.TxtName.Text);
    AssertEquals('lblPath should display parent folder', ExtractFilePath(FTestFile), dlg.LblPath.Text);
    AssertTrue('lblSize should include 31 bytes', Pos('31 bytes', dlg.LblSize.Text) > 0);
    AssertEquals('txtOctalMode should display 0644', '0644', dlg.TxtOctalMode.Text);
    AssertEquals('Owner access should be Read and write (index 0)', 0, dlg.CmbOwnerAccess.SelectedIndex);
    AssertEquals('Group access should be Read-only (index 1)', 1, dlg.CmbGroupAccess.SelectedIndex);
    AssertEquals('Others access should be Read-only (index 1)', 1, dlg.CmbOthersAccess.SelectedIndex);
    AssertFalse('chkExecutable should not be checked for 0644', dlg.ChkExecutable.Checked);
    AssertTrue('Title should contain file name', Pos('sample_doc.txt', dlg.Title) > 0);
  finally
    dlg.Free();
  end;
end;

procedure TFilePropertiesDialogTest.TestPropertiesDialogCreationFromDirectoryPath();
var
  dlg: TFilePropertiesDialog;
begin
  dlg := TFilePropertiesDialog.Create(FTestDir);
  try
    AssertNotNull('Dialog instance for directory must be created', dlg);
    AssertNotNull('txtName must be resolved', dlg.TxtName);
    AssertNotNull('lblType must be resolved', dlg.LblType);
    AssertNotNull('lblSize must be resolved', dlg.LblSize);
    AssertNotNull('lblFreeSpace must be resolved', dlg.LblFreeSpace);
    AssertNotNull('btnApplyEnclosed must be resolved', dlg.BtnApplyEnclosed);

    AssertTrue('lblType should indicate folder', Pos('Folder', dlg.LblType.Text) > 0);
    AssertTrue('lblFreeSpace should not be empty', dlg.LblFreeSpace.Text <> '');
    AssertEquals('lblPath should match test directory parent', ExtractFilePath(FTestDir), dlg.LblPath.Text);
  finally
    dlg.Free();
  end;
end;

procedure TFilePropertiesDialogTest.TestPropertiesDialogMultiSelection();
var
  items: array of TFileItem;
  dlg: TFilePropertiesDialog;
  f2Path: string;
begin
  f2Path := FTestDir + '/second_file.txt';
  with TFileStream.Create(f2Path, fmCreate) do
  try
    WriteBuffer('Second file content', 19);
  finally
    Free();
  end;

  try
    FModel.ScanDirectory(FTestDir);
    SetLength(items, 2);
    items[0] := FModel.Items[0];
    items[1] := FModel.Items[1];

    dlg := TFilePropertiesDialog.Create(items);
    try
      AssertNotNull('Multi-selection dialog must be created', dlg);
      AssertEquals('txtName should show 2 items selected', '2 items selected', dlg.TxtName.Text);
      AssertFalse('txtName should be disabled in multi-selection', dlg.TxtName.Enabled);
      AssertTrue('lblType should show 2 items', Pos('2 items', dlg.LblType.Text) > 0);
      AssertTrue('Title should show 2 items', Pos('2 Items', dlg.Title) > 0);
    finally
      dlg.Free();
    end;
  finally
    DeleteFile(f2Path);
  end;
end;

procedure TFilePropertiesDialogTest.TestOctalAndAccessDropdownSync();
begin
  // Test conversion functions
  AssertEquals('Octal 0755 string', '0755', OctalFromMode(&0755));
  AssertEquals('Octal 0644 string', '0644', OctalFromMode(&0644));
  AssertEquals('Octal 0700 string', '0700', OctalFromMode(&0700));

  AssertEquals('ModeFromOctal 0755', &0755, ModeFromOctal('0755', 0));
  AssertEquals('ModeFromOctal 644 (3-digit)', &0644, ModeFromOctal('644', 0));
  AssertEquals('ModeFromOctal invalid fallback', &0644, ModeFromOctal('invalid', &0644));
  AssertEquals('ModeFromOctal 999 fallback', &0644, ModeFromOctal('999', &0644));

  // Test FormatFileSize helper
  AssertEquals('FormatFileSize 0', '0 B', FormatFileSize(0));
  AssertEquals('FormatFileSize 500', '500 B', FormatFileSize(500));
  AssertEquals('FormatFileSize 2048', '2.0 KB', FormatFileSize(2048));
  AssertEquals('FormatFileSize negative', '--', FormatFileSize(-1));
end;

type
  TSizeProgressAccumulator = class
  public
    TotalBytes: Int64;
    FileCount: Int64;
    DirCount: Int64;
    Finished: Boolean;
    procedure HandleProgress(Sender: TObject; ATotalBytes, AFileCount, ADirCount: Int64; AIsFinished: Boolean);
  end;

procedure TSizeProgressAccumulator.HandleProgress(Sender: TObject; ATotalBytes, AFileCount, ADirCount: Int64; AIsFinished: Boolean);
begin
  TotalBytes := ATotalBytes;
  FileCount := AFileCount;
  DirCount := ADirCount;
  Finished := AIsFinished;
end;

procedure TFilePropertiesDialogTest.TestDirectorySizeThreadCalculation();
var
  treeDir, sub1, sub2: string;
  acc: TSizeProgressAccumulator;
  th: TDirectorySizeThread;
  fs: TFileStream;
begin
  treeDir := '/tmp/filesama_tree_' + IntToStr(GetProcessID());
  sub1 := treeDir + '/sub1';
  sub2 := sub1 + '/sub2';
  ForceDirectories(sub2);

  // file1: 10 bytes
  fs := TFileStream.Create(treeDir + '/file1.bin', fmCreate);
  try
    fs.WriteBuffer('1234567890', 10);
  finally
    fs.Free();
  end;

  // file2: 20 bytes
  fs := TFileStream.Create(sub1 + '/file2.bin', fmCreate);
  try
    fs.WriteBuffer('12345678901234567890', 20);
  finally
    fs.Free();
  end;

  // file3: 30 bytes
  fs := TFileStream.Create(sub2 + '/file3.bin', fmCreate);
  try
    fs.WriteBuffer('123456789012345678901234567890', 30);
  finally
    fs.Free();
  end;

  acc := TSizeProgressAccumulator.Create();
  try
    acc.TotalBytes := 0;
    acc.FileCount := 0;
    acc.DirCount := 0;
    acc.Finished := False;

    th := TDirectorySizeThread.Create(treeDir, @acc.HandleProgress);
    try
      th.WaitFor();
      AssertTrue('Thread must mark finished', th.IsFinished);
      AssertEquals('Total bytes must be 60', 60, th.TotalBytes);
      AssertEquals('File count must be 3', 3, th.FileCount);
      AssertEquals('Directory count must be 2', 2, th.DirCount);
    finally
      th.Free();
    end;
  finally
    acc.Free();
    DeleteFile(treeDir + '/file1.bin');
    DeleteFile(sub1 + '/file2.bin');
    DeleteFile(sub2 + '/file3.bin');
    RemoveDir(sub2);
    RemoveDir(sub1);
    RemoveDir(treeDir);
  end;
end;

procedure TFilePropertiesDialogTest.TestMimeAndDesktopAppDiscovery();
var
  cmd: string;
  mockDesktopPath: string;
  app: TXdgDesktopApp;
  lines: TStringList;
begin
  // 1. FormatLaunchCommand tests
  cmd := FormatLaunchCommand('gedit %U', '/tmp/foo.txt');
  AssertEquals('gedit %U expansion', 'gedit "/tmp/foo.txt"', cmd);

  cmd := FormatLaunchCommand('vlc --play-and-exit %F', '/tmp/video.mp4');
  AssertEquals('vlc %F expansion', 'vlc --play-and-exit "/tmp/video.mp4"', cmd);

  cmd := FormatLaunchCommand('nano', '/tmp/file.txt');
  AssertEquals('command without field codes appends file', 'nano "/tmp/file.txt"', cmd);

  // 2. ParseDesktopFile test with mock .desktop file
  mockDesktopPath := '/tmp/test_app_' + IntToStr(GetProcessID()) + '.desktop';
  lines := TStringList.Create();
  try
    lines.Add('[Desktop Entry]');
    lines.Add('Type=Application');
    lines.Add('Name=Test Editor');
    lines.Add('Exec=testedit %f');
    lines.Add('Icon=accessories-text-editor');
    lines.Add('Comment=Mock Editor for testing');
    lines.Add('MimeType=text/plain;text/x-pascal;');
    lines.SaveToFile(mockDesktopPath);

    AssertTrue('ParseDesktopFile must succeed on valid desktop file',
      ParseDesktopFile(mockDesktopPath, app));
    AssertEquals('App name parsed', 'Test Editor', app.Name);
    AssertEquals('App exec parsed', 'testedit %f', app.Exec);
    AssertEquals('App icon parsed', 'accessories-text-editor', app.Icon);
    AssertEquals('App comment parsed', 'Mock Editor for testing', app.Comment);
    AssertTrue('MimeTypes contains text/plain', Pos('text/plain', app.MimeTypes) > 0);
  finally
    lines.Free();
    DeleteFile(mockDesktopPath);
  end;
end;

procedure TFilePropertiesDialogTest.TestPermissionApplyAndRename();
var
  testFilePath, newFilePath: string;
  dlg: TFilePropertiesDialog;
  st: stat;
begin
  testFilePath := FTestDir + '/perm_test.txt';
  with TFileStream.Create(testFilePath, fmCreate) do
  try
    WriteBuffer('test apply', 10);
  finally
    Free();
  end;
  fpChmod(PChar(testFilePath), &0644);

  dlg := TFilePropertiesDialog.Create(testFilePath);
  try
    // Change permissions to 0755
    dlg.StagedMode := &0755;
    if dlg.TxtOctalMode <> nil then
      dlg.TxtOctalMode.Text := '0755';

    // Rename to perm_test_renamed.txt
    if dlg.TxtName <> nil then
      dlg.TxtName.Text := 'perm_test_renamed.txt';

    // Click Apply
    if (dlg.BtnApply <> nil) and Assigned(dlg.BtnApply.OnClick) then
      dlg.BtnApply.OnClick(dlg.BtnApply);

    newFilePath := FTestDir + '/perm_test_renamed.txt';
    AssertFalse('Old file path must no longer exist after rename', FileExists(testFilePath));
    AssertTrue('New file path must exist after rename', FileExists(newFilePath));

    // Check permissions of renamed file
    FillChar(st, SizeOf(st), 0);
    fpStat(PChar(newFilePath), st);
    AssertEquals('Permissions must match staged mode 0755', &0755, st.st_mode and 511);
  finally
    dlg.Free();
    DeleteFile(FTestDir + '/perm_test_renamed.txt');
    DeleteFile(testFilePath);
  end;
end;

procedure TFilePropertiesDialogTest.TestPropertiesDialogButtonsAndShortcuts();
var
  dlg: TFilePropertiesDialog;
begin
  // Test Cancel button
  dlg := TFilePropertiesDialog.Create(FTestDir);
  try
    AssertEquals('Initial modal result is 0', 0, dlg.ModalResult);
    if (dlg.BtnCancel <> nil) and Assigned(dlg.BtnCancel.OnClick) then
      dlg.BtnCancel.OnClick(dlg.BtnCancel);
    AssertEquals('Modal result after Cancel click is FT_MODAL_CANCEL', FT_MODAL_CANCEL, dlg.ModalResult);
  finally
    dlg.Free();
  end;

  // Test Ok button
  dlg := TFilePropertiesDialog.Create(FTestDir);
  try
    if (dlg.BtnOk <> nil) and Assigned(dlg.BtnOk.OnClick) then
      dlg.BtnOk.OnClick(dlg.BtnOk);
    AssertEquals('Modal result after Ok click is FT_MODAL_OK', FT_MODAL_OK, dlg.ModalResult);
  finally
    dlg.Free();
  end;

  // Test Escape key
  dlg := TFilePropertiesDialog.Create(FTestDir);
  try
    if Assigned(dlg.OnKey) then
      dlg.OnKey(dlg, $FF1B, True);
    AssertEquals('Modal result after Escape is FT_MODAL_CANCEL', FT_MODAL_CANCEL, dlg.ModalResult);
  finally
    dlg.Free();
  end;
end;

procedure TFilePropertiesDialogTest.TestPropertiesDialogCenterOnWindow();
var
  parentWin: TFtWindow;
  dlg: TFilePropertiesDialog;
  dlgX, dlgY: Integer;
begin
  parentWin := TFtWindow.Create(800, 600, 'ParentWin');
  try
    parentWin.SetPosition(100, 150);
    dlg := TFilePropertiesDialog.Create(FTestDir, parentWin);
    try
      dlg.GetPosition(dlgX, dlgY);
      // Parent: 100, 150, 800x600 -> Center: 100 + (800-480)/2 = 260, 150 + (600-560)/2 = 170
      AssertEquals('Dialog X position centered on parent window', 260, dlgX);
      AssertEquals('Dialog Y position centered on parent window', 170, dlgY);
      AssertEquals('Dialog X property centered on parent window', 260, dlg.X);
      AssertEquals('Dialog Y property centered on parent window', 170, dlg.Y);
    finally
      dlg.Free();
    end;
  finally
    parentWin.Free();
  end;
end;

initialization
  RegisterTest(TFilePropertiesDialogTest);

end.
