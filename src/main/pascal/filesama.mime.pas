// filesama.mime.pas — XDG desktop entry and MIME association resolver
// Copyright (c) 2026 Dio Affriza — SPDX-License-Identifier: MPL-2.0

unit FileSama.Mime;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Process, BaseUnix, Unix;

type
  TXdgDesktopApp = record
    DesktopId: string;
    Name: string;
    Exec: string;
    Icon: string;
    Comment: string;
    MimeTypes: string;
    IsDefault: Boolean;
    FilePath: string;
  end;
  TXdgDesktopAppArray = array of TXdgDesktopApp;

function GetDefaultAppForMime(const AMimeType: string): string;
function SetDefaultAppForMime(const AMimeType, ADesktopId: string): Boolean;
function ParseDesktopFile(const AFilePath: string; out App: TXdgDesktopApp): Boolean;
function FindAppsForMime(const AMimeType: string): TXdgDesktopAppArray;
function FormatLaunchCommand(const AExec, AFilePath: string): string;
function LaunchAppWithFile(const AExec, AFilePath: string): Boolean;

implementation

function GetDefaultAppForMime(const AMimeType: string): string;
var
  outStr: string;
  cfgPath: string;
  lines: TStringList;
  i: Integer;
  inSection: Boolean;
  line, key, val: string;
  eqPos, semiPos: Integer;
begin
  Result := '';
  if AMimeType = '' then Exit;

  // 1. Try xdg-mime command first
  if RunCommand('xdg-mime', ['query', 'default', AMimeType], outStr) then
  begin
    outStr := Trim(outStr);
    if outStr <> '' then
      Exit(outStr);
  end;

  // 2. Fallback to parsing ~/.config/mimeapps.list
  cfgPath := IncludeTrailingPathDelimiter(GetEnvironmentVariable('HOME')) + '.config/mimeapps.list';
  if FileExists(cfgPath) then
  begin
    lines := TStringList.Create();
    try
      lines.LoadFromFile(cfgPath);
      inSection := False;
      for i := 0 to lines.Count - 1 do
      begin
        line := Trim(lines[i]);
        if (line <> '') and (line[1] = '[') then
        begin
          inSection := SameText(line, '[Default Applications]') or SameText(line, '[Added Associations]');
          Continue;
        end;

        if inSection then
        begin
          eqPos := Pos('=', line);
          if eqPos > 0 then
          begin
            key := Trim(Copy(line, 1, eqPos - 1));
            if SameText(key, AMimeType) then
            begin
              val := Trim(Copy(line, eqPos + 1, MaxInt));
              semiPos := Pos(';', val);
              if semiPos > 0 then
                Result := Trim(Copy(val, 1, semiPos - 1))
              else
                Result := val;
              Exit;
            end;
          end;
        end;
      end;
    finally
      lines.Free();
    end;
  end;
end;

function SetDefaultAppForMime(const AMimeType, ADesktopId: string): Boolean;
var
  cfgDir, cfgPath: string;
  lines: TStringList;
  i, insertIdx, defSecIdx: Integer;
  inDefSection: Boolean;
  line, key: string;
  eqPos: Integer;
  found: Boolean;
begin
  Result := False;
  if (AMimeType = '') or (ADesktopId = '') then Exit;

  // 1. Execute xdg-mime default
  RunCommand('xdg-mime', ['default', ADesktopId, AMimeType], line);

  // 2. Also ensure ~/.config/mimeapps.list is explicitly updated
  cfgDir := IncludeTrailingPathDelimiter(GetEnvironmentVariable('HOME')) + '.config';
  cfgPath := IncludeTrailingPathDelimiter(cfgDir) + 'mimeapps.list';
  ForceDirectories(cfgDir);

  lines := TStringList.Create();
  try
    if FileExists(cfgPath) then
      lines.LoadFromFile(cfgPath);

    inDefSection := False;
    defSecIdx := -1;
    insertIdx := -1;
    found := False;

    for i := 0 to lines.Count - 1 do
    begin
      line := Trim(lines[i]);
      if SameText(line, '[Default Applications]') then
      begin
        inDefSection := True;
        defSecIdx := i;
        insertIdx := i + 1;
        Continue;
      end
      else if (line <> '') and (line[1] = '[') then
      begin
        inDefSection := False;
        Continue;
      end;

      if inDefSection then
      begin
        eqPos := Pos('=', line);
        if eqPos > 0 then
        begin
          key := Trim(Copy(line, 1, eqPos - 1));
          if SameText(key, AMimeType) then
          begin
            lines[i] := Format('%s=%s;', [AMimeType, ADesktopId]);
            found := True;
            Break;
          end;
        end;
        insertIdx := i + 1;
      end;
    end;

    if not found then
    begin
      if defSecIdx = -1 then
      begin
        lines.Insert(0, '[Default Applications]');
        lines.Insert(1, Format('%s=%s;', [AMimeType, ADesktopId]));
      end
      else
        lines.Insert(insertIdx, Format('%s=%s;', [AMimeType, ADesktopId]));
    end;

    lines.SaveToFile(cfgPath);
    Result := True;
  finally
    lines.Free();
  end;
end;

function ParseDesktopFile(const AFilePath: string; out App: TXdgDesktopApp): Boolean;
var
  lines: TStringList;
  i, eqPos: Integer;
  inEntry: Boolean;
  line, key, val: string;
begin
  App.DesktopId := ExtractFileName(AFilePath);
  App.Name := '';
  App.Exec := '';
  App.Icon := '';
  App.Comment := '';
  App.MimeTypes := '';
  App.IsDefault := False;
  App.FilePath := AFilePath;

  if not FileExists(AFilePath) then
    Exit(False);

  lines := TStringList.Create();
  try
    lines.LoadFromFile(AFilePath);
    inEntry := False;

    for i := 0 to lines.Count - 1 do
    begin
      line := Trim(lines[i]);
      if line = '' then Continue;
      if (line[1] = '#') then Continue;

      if (line[1] = '[') then
      begin
        inEntry := (line = '[Desktop Entry]');
        Continue;
      end;

      if not inEntry then Continue;

      eqPos := Pos('=', line);
      if eqPos <= 0 then Continue;

      key := Trim(Copy(line, 1, eqPos - 1));
      val := Trim(Copy(line, eqPos + 1, MaxInt));

      if (key = 'NoDisplay') and SameText(val, 'true') then
        Exit(False);
      if (key = 'Hidden') and SameText(val, 'true') then
        Exit(False);
      if (key = 'Type') and not SameText(val, 'Application') then
        Exit(False);

      if key = 'Name' then
      begin
        if App.Name = '' then App.Name := val;
      end
      else if key = 'Exec' then
        App.Exec := val
      else if key = 'Icon' then
        App.Icon := val
      else if key = 'Comment' then
      begin
        if App.Comment = '' then App.Comment := val;
      end
      else if key = 'MimeType' then
        App.MimeTypes := val;
    end;

    Result := (App.Name <> '') and (App.Exec <> '');
  finally
    lines.Free();
  end;
end;

function FindAppsForMime(const AMimeType: string): TXdgDesktopAppArray;
var
  dirs: array[0..2] of string;
  seenIds: TStringList;
  defaultId: string;
  d, i: Integer;
  sr: TSearchRec;
  fullPath: string;
  app: TXdgDesktopApp;
  count: Integer;
  mimePattern: string;
  targetMime: string;

  procedure SortApps();
  var
    j, k: Integer;
    tmp: TXdgDesktopApp;
  begin
    for j := 0 to count - 2 do
      for k := j + 1 to count - 1 do
      begin
        if (not Result[j].IsDefault and Result[k].IsDefault) or
           ((Result[j].IsDefault = Result[k].IsDefault) and (CompareText(Result[j].Name, Result[k].Name) > 0)) then
        begin
          tmp := Result[j];
          Result[j] := Result[k];
          Result[k] := tmp;
        end;
      end;
  end;

begin
  Result := nil;
  count := 0;
  if AMimeType = '' then Exit;

  targetMime := LowerCase(Trim(AMimeType));
  mimePattern := targetMime + ';';
  defaultId := GetDefaultAppForMime(targetMime);

  dirs[0] := IncludeTrailingPathDelimiter(GetEnvironmentVariable('HOME')) + '.local/share/applications';
  dirs[1] := '/usr/local/share/applications';
  dirs[2] := '/usr/share/applications';

  seenIds := TStringList.Create();
  try
    for d := Low(dirs) to High(dirs) do
    begin
      if not DirectoryExists(dirs[d]) then Continue;
      if FindFirst(IncludeTrailingPathDelimiter(dirs[d]) + '*.desktop', faAnyFile, sr) = 0 then
      begin
        try
          repeat
            if (sr.Name <> '.') and (sr.Name <> '..') then
            begin
              if seenIds.IndexOf(sr.Name) >= 0 then
                Continue;

              fullPath := IncludeTrailingPathDelimiter(dirs[d]) + sr.Name;
              if ParseDesktopFile(fullPath, app) then
              begin
                seenIds.Add(app.DesktopId);
                // Check if this app supports target MIME
                if (Pos(mimePattern, LowerCase(app.MimeTypes) + ';') > 0) or
                   (SameText(app.DesktopId, defaultId)) then
                begin
                  app.IsDefault := SameText(app.DesktopId, defaultId);
                  SetLength(Result, count + 1);
                  Result[count] := app;
                  Inc(count);
                end;
              end;
            end;
          until FindNext(sr) <> 0;
        finally
          FindClose(sr);
        end;
      end;
    end;

    if count > 1 then
      SortApps();
  finally
    seenIds.Free();
  end;
end;

function FormatLaunchCommand(const AExec, AFilePath: string): string;
var
  cmd: string;
  i: Integer;
  quotedFile: string;
  hasToken: Boolean;
const
  Tokens: array[0..5] of string = ('%f', '%F', '%u', '%U', '%d', '%D');
begin
  hasToken := False;
  quotedFile := '"' + AFilePath + '"';
  cmd := AExec;

  // Strip optional single-letter field codes like %i, %c, %k
  for i := 0 to High(Tokens) do
  begin
    if Pos(Tokens[i], cmd) > 0 then
    begin
      cmd := StringReplace(cmd, Tokens[i], quotedFile, [rfReplaceAll]);
      hasToken := True;
    end;
  end;

  // Clean trailing field codes like %i, %c, %k
  cmd := StringReplace(cmd, '%i', '', [rfReplaceAll]);
  cmd := StringReplace(cmd, '%c', '', [rfReplaceAll]);
  cmd := StringReplace(cmd, '%k', '', [rfReplaceAll]);
  cmd := Trim(cmd);

  if not hasToken then
    cmd := cmd + ' ' + quotedFile;

  Result := cmd;
end;

function LaunchAppWithFile(const AExec, AFilePath: string): Boolean;
var
  cmd: string;
begin
  cmd := FormatLaunchCommand(AExec, AFilePath) + ' >/dev/null 2>&1 &';
  fpSystem(PChar(cmd));
  Result := True;
end;

end.
