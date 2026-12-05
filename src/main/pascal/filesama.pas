// filesama.pas — modern desktop file manager for Samarinda DE
// Copyright (c) 2026 Dio Affriza — SPDX-License-Identifier: MPL-2.0

program filesama;

{$mode objfpc}{$H+}

uses
  {$IFDEF UNIX}
  cthreads, BaseUnix,
  {$ENDIF}
  Classes, SysUtils,
  ftpas, ftpas.app, ftpas.types,
  FileSama.Styles, FileSama.Window, FileSama.Operations;

var
  MainWindow: TFileSamaWindow;
  OpsManager: TFileOperationsManager;
  targetPath: string;
  isOpsServer: Boolean;
  i: Integer;

function GetTargetDirectory(): string;
var
  i: Integer;
begin
  Result := '';
  for i := 1 to ParamCount() do
  begin
    if (ParamStr(i) <> '') and (ParamStr(i)[1] <> '-') then
    begin
      Result := ParamStr(i);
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
  {$IFDEF UNIX}
  fpSignal(SIGPIPE, SignalHandler(SIG_IGN));
  {$ENDIF}

  isOpsServer := False;
  for i := 1 to ParamCount() do
  begin
    if (ParamStr(i) = '--help') or (ParamStr(i) = '-h') then
    begin
      PrintHelp();
      Exit;
    end
    else if (ParamStr(i) = '--operations') or (ParamStr(i) = '--ops-server') then
    begin
      isOpsServer := True;
      Break;
    end
    else if (ParamStr(i) = '--dark') or (ParamStr(i) = '-d') then
      FtApp().DarkMode := True
    else if (ParamStr(i) = '--light') or (ParamStr(i) = '-l') then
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
        if (ParamStr(i) = '--grid') or (ParamStr(i) = '--icons') or (ParamStr(i) = '--icon') then
          MainWindow.ApplyCliViewMode(fsvmGrid);
      end;
      MainWindow.Show();
      FtApp().Run();
    finally
      MainWindow.Free();
    end;
  end;
end.
