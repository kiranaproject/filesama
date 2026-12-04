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
  FileSama.Window, FileSama.Operations;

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

begin
  {$IFDEF UNIX}
  fpSignal(SIGPIPE, SignalHandler(SIG_IGN));
  {$ENDIF}

  isOpsServer := False;
  for i := 1 to ParamCount() do
  begin
    if (ParamStr(i) = '--operations') or (ParamStr(i) = '--ops-server') then
    begin
      isOpsServer := True;
      Break;
    end;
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
