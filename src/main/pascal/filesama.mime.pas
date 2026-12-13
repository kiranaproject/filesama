// filesama.mime.pas — XDG desktop entry and MIME association resolver
// Copyright (c) 2026 Dio Affriza — SPDX-License-Identifier: MPL-2.0

unit FileSama.Mime;

interface

uses
  Classes, SysUtils, StrUtils, Generics.Collections, IO.Files, Floria.DynLib;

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

function c_system(ACmd: PChar): cint; external 'c' name 'system';

function GetDefaultAppForMime(const AMimeType: string): string;
var
  outStr: string;
  cfgPath: string;
  lines: TStringList;
  i: Int32;
  inSection: Boolean;
  line, key, val: string;
  eqPos, semiPos: Int32;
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
        if (line <> '') and (line[0] = Ord('[')) then
        begin
          inSection := SameText(line, '[Default Applications]') or SameText(line, '[Added Associations]');
          Continue;
        end;

        if inSection then
        begin
          eqPos := Pos('=', line);
          if eqPos >= 0 then
          begin
            key := Trim(Copy(line, 0, eqPos));
            if SameText(key, AMimeType) then
            begin
              val := Trim(Copy(line, eqPos + 1, Length(line) - eqPos - 1));
              semiPos := Pos(';', val);
              if semiPos >= 0 then
                Result := Trim(Copy(val, 0, semiPos))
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
  i, insertIdx, defSecIdx: Int32;
  inDefSection: Boolean;
  line, key: string;
  eqPos: Int32;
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
      else if (line <> '') and (line[0] = Ord('[')) then
      begin
        inDefSection := False;
        Continue;
      end;

      if inDefSection then
      begin
        eqPos := Pos('=', line);
        if eqPos >= 0 then
        begin
          key := Trim(Copy(line, 0, eqPos));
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
  i, eqPos: Int32;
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
      if line[0] = Ord('#') then Continue;

      if line[0] = Ord('[') then
      begin
        inEntry := (line = '[Desktop Entry]');
        Continue;
      end;

      if not inEntry then Continue;

      eqPos := Pos('=', line);
      if eqPos < 0 then Continue;

      key := Trim(Copy(line, 0, eqPos));
      val := Trim(Copy(line, eqPos + 1, Length(line) - eqPos - 1));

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
  d, i: Int32;
  entries: TList<TDirEntry>;
  entry: TDirEntry;
  fullPath: string;
  app: TXdgDesktopApp;
  count: Int32;
  mimePattern: string;
  targetMime: string;

  procedure SortApps();
  var
    j, k: Int32;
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
      try
        entries := ListDirectory(dirs[d]);
      except
        entries := nil;
      end;
      if entries = nil then Continue;

      try
        for i := 0 to entries.Count - 1 do
        begin
          entry := entries[i];
          if not MatchGlob(entry.Name, '*.desktop') then Continue;
          if seenIds.IndexOf(entry.Name) >= 0 then Continue;

          fullPath := IncludeTrailingPathDelimiter(dirs[d]) + entry.Name;
          if ParseDesktopFile(fullPath, app) then
          begin
            seenIds.Add(app.DesktopId);
            // Check if this app supports target MIME
            if (Pos(mimePattern, LowerCase(app.MimeTypes) + ';') >= 0) or
               (SameText(app.DesktopId, defaultId)) then
            begin
              app.IsDefault := SameText(app.DesktopId, defaultId);
              SetLength(Result, count + 1);
              Result[count] := app;
              Inc(count);
            end;
          end;
        end;
      finally
        entries.Free();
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
  i: Int32;
  quotedFile: string;
  hasToken: Boolean;
  tokens: array[0..5] of string;
begin
  hasToken := False;
  quotedFile := '"' + AFilePath + '"';
  cmd := AExec;
  tokens[0] := '%f';
  tokens[1] := '%F';
  tokens[2] := '%u';
  tokens[3] := '%U';
  tokens[4] := '%d';
  tokens[5] := '%D';

  // Strip optional single-letter field codes like %i, %c, %k
  for i := 0 to High(tokens) do
  begin
    if Pos(tokens[i], cmd) >= 0 then
    begin
      cmd := ReplaceAll(cmd, tokens[i], quotedFile);
      hasToken := True;
    end;
  end;

  // Clean trailing field codes like %i, %c, %k
  cmd := ReplaceAll(cmd, '%i', '');
  cmd := ReplaceAll(cmd, '%c', '');
  cmd := ReplaceAll(cmd, '%k', '');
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
  c_system(PChar(cmd));
  Result := True;
end;

end.
