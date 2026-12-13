// filesama.pas — modern desktop file manager for Samarinda DE
// Copyright (c) 2026 Dio Affriza — SPDX-License-Identifier: MPL-2.0

program filesama;

uses
  Classes, SysUtils, Floria.DynLib, Floria.Toolkit,
  FileSama.Styles, FileSama.Window, FileSama.Operations;

function c_signal(sig: cint; handler: Int64): Int64; external 'c' name 'signal';

var
  MainWindow: TFileSamaWindow;
  OpsManager: TFileOperationsManager;
  targetPath: string;
  isOpsServer: Boolean;
  i: Int32;
  arg: string;

function GetTargetDirectory(): string;
var
  k: Int32;
  a: string;
begin
  Result := '';
  for k := 1 to ParamCount() do
  begin
    a := ParamStr(k);
    if (a <> '') and (a[0] <> Ord('-')) then
    begin
      Result := a;
      Break;
    end;
  end;
end;

procedure PrintHelp();
begin
  WriteLn('filesama — Samarinda Desktop File Manager');
  WriteLn('Usage: filesama [options] [directory]');
  WriteLn('');
  WriteLn('Options:');
  WriteLn('  --grid, --icons    Start in icon grid view');
  WriteLn('  -d, --dark         Force dark mode');
  WriteLn('  -l, --light        Force light mode');
  WriteLn('  --operations       Run background file operations IPC server');
  WriteLn('  -h, --help         Show this help message');
end;

begin
  c_signal(13, 1); // SIGPIPE -> SIG_IGN

  isOpsServer := False;
  for i := 1 to ParamCount() do
  begin
    arg := ParamStr(i);
    if (arg = '--help') or (arg = '-h') then
    begin
      PrintHelp();
      Exit;
    end
    else if (arg = '--operations') or (arg = '--ops-server') then
    begin
      isOpsServer := True;
      Break;
    end
    else if (arg = '--dark') or (arg = '-d') then
      FtApp().DarkMode := True
    else if (arg = '--light') or (arg = '-l') then
      FtApp().DarkMode := False;
  end;

  if isOpsServer then
  begin
    OpsManager := GetSharedOperationsManager();
    try
      OpsManager.Run();
    finally
      OpsManager.Free();
    end;
  end
  else
  begin
    ApplyFileSamaStyles();
    targetPath := GetTargetDirectory();
    MainWindow := TFileSamaWindow.Create(targetPath);
    try
      for i := 1 to ParamCount() do
      begin
        arg := ParamStr(i);
        if (arg = '--grid') or (arg = '--icons') or (arg = '--icon') then
          MainWindow.ApplyCliViewMode(fsvmGrid);
      end;
      MainWindow.Show();
      FtApp().Run();
    finally
      MainWindow.Free();
    end;
  end;
end.
