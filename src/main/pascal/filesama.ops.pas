// filesama.ops.pas — filesystem operations, path helpers, and process launching
// Copyright (c) 2026 Dio Affriza — SPDX-License-Identifier: MPL-2.0

unit FileSama.Ops;

interface

uses
  Classes, SysUtils, StrUtils, DateUtils, Generics.Collections, IO.Files, IO.Process,
  Floria.DynLib, Floria.Toolkit, Floria.Toolkit.Types,
  FileSama.Ops.Ipc;

type
  TStringArray = array of string;

  TStorageDevice = record
    Name       : string;
    DevPath    : string;
    MountPoint : string;
    VolumeLabel: string;
    FsType     : string;
    SizeStr    : string;
    Model      : string;
    IsRemovable: Boolean;
  end;
  TStorageDeviceArray = array of TStorageDevice;

function  GetHomeDir(): string;
function  GetDesktopDir(): string;
function  GetDocumentsDir(): string;
function  GetDownloadsDir(): string;
function  GetPicturesDir(): string;
function  GetMusicDir(): string;
function  GetVideosDir(): string;
function  GetTrashDir(): string;
function  GetTrashFilesDir(): string;
function  GetTrashInfoDir(): string;
function  GetParentPath(const APath: string): string;
function  FormatPathDisplay(const APath: string): string;
function  GetAvailableDiskSpace(const APath: string): string;

function  PathToUri(const APath: string): string;
function  UriToPath(const AUri: string): string;

{ FreeDesktop File Clipboard (x-special/gnome-copied-files) }
procedure SetFileClipboard(const APaths: array of string; ACut: Boolean);
function  HasFileClipboard(): Boolean;
function  GetFileClipboard(out APaths: TStringArray; out AIsCut: Boolean): Boolean;
function  PasteClipboard(const ADestDir: string): Int32;
function  PasteClipboardAsync(const ADestDir: string; out AJobId: string; AClient: TFileOpsIpcClient = nil): Boolean;
function  TrashItemsAsync(const APaths: array of string; out AJobId: string; AClient: TFileOpsIpcClient = nil): Boolean;
function  DeleteItemsAsync(const APaths: array of string; out AJobId: string; AClient: TFileOpsIpcClient = nil): Boolean;
function  TransferItemsAsync(const AOpType: string; const ASources: array of string;
                             const ADestDir: string; const ACollision: string;
                             out AJobId: string; AClient: TFileOpsIpcClient = nil): Boolean;
function  CopyOrMoveItemSync(const ASrcPath, ADestDir: string; AMove: Boolean): Boolean;
function  AreSameFilesystem(const APathA, APathB: string): Boolean;
function  CreateSymlink(const ATargetPath, ADestDir: string; out ALinkPath: string): Boolean;

{ FreeDesktop Trash Specification (~/.local/share/Trash) }
function  IsTrashPath(const APath: string): Boolean;
function  GetTrashInfoOriginalPath(const AInfoFile: string): string;
function  TrashItem(const APath: string): Boolean;
function  RestoreTrashItem(const ATrashedFilePath: string; out ARestoredPath: string): Boolean;
function  RestoreTrashItems(const APaths: array of string): Int32;
function  DeletePermanently(const APath: string): Boolean;
function  GetTrashItemCount(): Int32;
function  EmptyTrash(): Boolean;

procedure LaunchFile(const APath: string);
procedure LaunchTerminalAt(const APath: string);
function  CreateNewFolder(const AParentPath, AFolderName: string): Boolean;
function  DeleteItem(const APath: string): Boolean;
function  RenameItem(const AOldPath, ANewPath: string): Boolean;

function  GetStorageDevices(): TStorageDeviceArray;
function  MountBlockDevice(const ADevPath: string; out AMountPath: string): Boolean;

implementation

type
  TStatVFS = record
    f_bsize   : culong;
    f_frsize  : culong;
    f_blocks  : culong;
    f_bfree   : culong;
    f_bavail  : culong;
    f_files   : culong;
    f_ffree   : culong;
    f_favail  : culong;
    f_fsid    : culong;
    f_flag    : culong;
    f_namemax : culong;
    __f_spare : array[0..5] of cint;
  end;

  TLinuxStatBuf = array[0..143] of Byte;
  PUInt64 = ^UInt64;

function libc_system(cmd: PChar): cint; external 'c' name 'system';
function c_statvfs(path: PChar; var buf: TStatVFS): cint; external 'c' name 'statvfs';
function c_stat(path: PChar; buf: Pointer): cint; external 'c' name 'stat';

function LastDotPos(const S: string): Int32;
var
  i: Int32;
begin
  for i := Length(S) - 1 downto 0 do
  begin
    if S[i] = Ord('.') then
      Exit(i);
  end;
  Result := -1;
end;

function CleanPathSlashes(const APath: string): string;
begin
  Result := APath;
  while (Length(Result) > 1) and (Result[Length(Result) - 1] = Ord('/')) do
    SetLength(Result, Length(Result) - 1);
end;

function GetHomeDir(): string;
begin
  Result := GetEnvironmentVariable('HOME');
  if Result = '' then
    Result := '/home/' + GetEnvironmentVariable('USER');
  if Result = '' then
    Result := '/';
end;

function GetDesktopDir(): string;
begin
  Result := GetHomeDir() + '/Desktop';
  if not DirectoryExists(Result) then
    Result := GetHomeDir();
end;

function GetDocumentsDir(): string;
begin
  Result := GetHomeDir() + '/Documents';
  if not DirectoryExists(Result) then
    Result := GetHomeDir();
end;

function GetDownloadsDir(): string;
begin
  Result := GetHomeDir() + '/Downloads';
  if not DirectoryExists(Result) then
    Result := GetHomeDir();
end;

function GetPicturesDir(): string;
begin
  Result := GetHomeDir() + '/Pictures';
  if not DirectoryExists(Result) then
    Result := GetHomeDir();
end;

function GetMusicDir(): string;
begin
  Result := GetHomeDir() + '/Music';
  if not DirectoryExists(Result) then
    Result := GetHomeDir();
end;

function GetVideosDir(): string;
begin
  Result := GetHomeDir() + '/Videos';
  if not DirectoryExists(Result) then
    Result := GetHomeDir();
end;

function GetTrashDir(): string;
begin
  Result := GetHomeDir() + '/.local/share/Trash';
end;

function GetTrashFilesDir(): string;
begin
  Result := GetTrashDir() + '/files';
end;

function GetTrashInfoDir(): string;
begin
  Result := GetTrashDir() + '/info';
end;

function GetParentPath(const APath: string): string;
var
  p: string;
begin
  p := CleanPathSlashes(Trim(APath));
  Result := CleanPathSlashes(ExtractFilePath(p));
  if Result = '' then
    Result := '/';
end;

function FormatPathDisplay(const APath: string): string;
var
  home: string;
begin
  home := GetHomeDir();
  if APath = home then
    Result := '~'
  else if StartsStr(home + '/', APath) then
    Result := '~/' + Copy(APath, Length(home) + 1, Length(APath) - Length(home) - 1)
  else
    Result := APath;
end;

function GetAvailableDiskSpace(const APath: string): string;
var
  buf: TStatVFS;
  freeBytes: Int64;
const
  GB = 1024 * 1024 * 1024;
  MB = 1024 * 1024;
begin
  FillByte(buf, SizeOf(buf), 0);
  if c_statvfs(PChar(APath), buf) = 0 then
  begin
    freeBytes := Int64(buf.f_bavail) * Int64(buf.f_frsize);
    if freeBytes >= GB then
      Result := Format('%.1f GB free', [freeBytes / GB])
    else
      Result := Format('%.1f MB free', [freeBytes / MB]);
  end
  else
    Result := '';
end;

procedure LaunchFile(const APath: string);
var
  cmd: string;
begin
  if not FileExists(APath) and not DirectoryExists(APath) then Exit;
  cmd := 'xdg-open "' + APath + '" >/dev/null 2>&1 &';
  libc_system(PChar(cmd));
end;

procedure LaunchTerminalAt(const APath: string);
var
  cmd: string;
begin
  if FileExists('/home/afumi/Documents/projects/kirana/consolesama/target/consolesama') then
    cmd := 'cd "' + APath + '" && /home/afumi/Documents/projects/kirana/consolesama/target/consolesama >/dev/null 2>&1 &'
  else
    cmd := 'cd "' + APath + '" && x-terminal-emulator >/dev/null 2>&1 || xterm >/dev/null 2>&1 &';
  libc_system(PChar(cmd));
end;

function CreateNewFolder(const AParentPath, AFolderName: string): Boolean;
var
  target: string;
begin
  target := IncludeTrailingPathDelimiter(AParentPath) + AFolderName;
  Result := ForceDirectories(target);
end;

function DeleteItem(const APath: string): Boolean;
begin
  if DirectoryExists(APath) then
  begin
    try
      DeleteTree(APath);
      Result := True;
    except
      Result := False;
    end;
  end
  else if FileExists(APath) then
  begin
    try
      DeleteFile(APath);
      Result := not FileExists(APath);
    except
      Result := False;
    end;
  end
  else
    Result := False;
end;

function RenameItem(const AOldPath, ANewPath: string): Boolean;
begin
  Result := RenameFile(AOldPath, ANewPath);
end;

function PathToUri(const APath: string): string;
var
  i: Int32;
  b: Byte;
begin
  Result := 'file://';
  for i := 0 to Length(APath) - 1 do
  begin
    b := Byte(APath[i]);
    if ((b >= Ord('A')) and (b <= Ord('Z'))) or
       ((b >= Ord('a')) and (b <= Ord('z'))) or
       ((b >= Ord('0')) and (b <= Ord('9'))) or
       (b = Ord('-')) or (b = Ord('_')) or (b = Ord('.')) or
       (b = Ord('~')) or (b = Ord('/')) then
      Result := Result + Chr(b)
    else
      Result := Result + '%' + IntToHex(Int64(b), 2);
  end;
end;

function UriToPath(const AUri: string): string;
var
  s: string;
  i, codeVal: Int32;
  hexStr: string;
begin
  s := Trim(AUri);
  if StartsStr('file://localhost/', s) then
    s := Copy(s, 16, Length(s) - 16)
  else if StartsStr('file://localhost', s) then
    s := Copy(s, 16, Length(s) - 16)
  else if StartsStr('file:///', s) then
    s := Copy(s, 7, Length(s) - 7)
  else if StartsStr('file://', s) then
    s := Copy(s, 7, Length(s) - 7);

  Result := '';
  i := 0;
  while i < Length(s) do
  begin
    if (s[i] = Ord('%')) and (i + 2 < Length(s)) then
    begin
      hexStr := '$' + Copy(s, i + 1, 2);
      codeVal := StrToIntDef(hexStr, -1);
      if codeVal >= 0 then
      begin
        Result := Result + Chr(codeVal);
        Inc(i, 3);
        Continue;
      end;
    end;
    Result := Result + Chr(s[i]);
    Inc(i);
  end;
end;

procedure SetFileClipboard(const APaths: array of string; ACut: Boolean);
var
  payload: string;
  i: Int32;
begin
  if Length(APaths) = 0 then Exit;
  if ACut then
    payload := 'cut' + LineEnding
  else
    payload := 'copy' + LineEnding;

  for i := 0 to High(APaths) do
  begin
    if APaths[i] <> '' then
      payload := payload + PathToUri(APaths[i]) + LineEnding;
  end;

  FtApp().ClipboardText := payload;
end;

function HasFileClipboard(): Boolean;
var
  clip: string;
begin
  clip := Trim(FtApp().ClipboardText);
  Result := StartsStr('copy' + #10, clip) or StartsStr('copy' + #13#10, clip) or
            StartsStr('cut' + #10, clip) or StartsStr('cut' + #13#10, clip);
end;

function GetFileClipboard(out APaths: TStringArray; out AIsCut: Boolean): Boolean;
var
  lines: TList<string>;
  clip, firstLine, uriLine, pathStr: string;
  i: Int32;
begin
  SetLength(APaths, 0);
  AIsCut := False;
  Result := False;

  clip := Trim(FtApp().ClipboardText);
  if clip = '' then Exit;

  lines := SplitLines(clip);
  try
    if lines.Count < 2 then Exit;

    firstLine := LowerCase(Trim(lines[0]));
    if firstLine = 'cut' then
      AIsCut := True
    else if firstLine = 'copy' then
      AIsCut := False
    else
      Exit;

    for i := 1 to lines.Count - 1 do
    begin
      uriLine := Trim(lines[i]);
      if uriLine = '' then Continue;
      pathStr := UriToPath(uriLine);
      if (pathStr <> '') and (FileExists(pathStr) or DirectoryExists(pathStr)) then
      begin
        SetLength(APaths, Length(APaths) + 1);
        APaths[High(APaths)] := pathStr;
      end;
    end;

    Result := Length(APaths) > 0;
  finally
    lines.Free();
  end;
end;

function MakeUniqueDestination(const ADestDir, AFileName: string): string;
var
  baseName, ext, candidate: string;
  dotPos, counter: Int32;
begin
  dotPos := LastDotPos(AFileName);
  if (dotPos > 0) and not DirectoryExists(ADestDir + '/' + AFileName) then
  begin
    baseName := Copy(AFileName, 0, dotPos);
    ext := Copy(AFileName, dotPos, Length(AFileName) - dotPos);
  end
  else
  begin
    baseName := AFileName;
    ext := '';
  end;

  candidate := ADestDir + '/' + AFileName;
  if not FileExists(candidate) and not DirectoryExists(candidate) then
    Exit(candidate);

  counter := 1;
  repeat
    if counter = 1 then
      candidate := Format('%s/%s (copy)%s', [ADestDir, baseName, ext])
    else
      candidate := Format('%s/%s (copy %d)%s', [ADestDir, baseName, counter, ext]);
    Inc(counter);
  until not FileExists(candidate) and not DirectoryExists(candidate);

  Result := candidate;
end;

function CopyFileInternal(const ASrc, ADst: string): Boolean;
begin
  try
    CopyFile(ASrc, ADst, True, True);
    Result := True;
  except
    Result := False;
  end;
end;

function CopyDirectoryInternal(const ASrc, ADst: string): Boolean;
begin
  try
    CopyTree(ASrc, ADst, True);
    Result := True;
  except
    Result := False;
  end;
end;

function DeletePermanently(const APath: string): Boolean;
begin
  try
    DeleteTree(APath);
    Result := True;
  except
    Result := False;
  end;
end;

function TrashItem(const APath: string): Boolean;
var
  filesDir, infoDir: string;
  fileName, destFile, infoFile, baseName, ext: string;
  counter, dotPos: Int32;
  infoContent, dtStr: string;
begin
  Result := False;
  if not FileExists(APath) and not DirectoryExists(APath) then Exit;

  filesDir := GetTrashFilesDir();
  infoDir := GetTrashInfoDir();

  ForceDirectories(filesDir);
  ForceDirectories(infoDir);

  fileName := ExtractFileName(APath);
  dotPos := LastDotPos(fileName);
  if (dotPos > 0) and not DirectoryExists(APath) then
  begin
    baseName := Copy(fileName, 0, dotPos);
    ext := Copy(fileName, dotPos, Length(fileName) - dotPos);
  end
  else
  begin
    baseName := fileName;
    ext := '';
  end;

  destFile := filesDir + '/' + fileName;
  infoFile := infoDir + '/' + fileName + '.trashinfo';
  counter := 1;
  while FileExists(destFile) or DirectoryExists(destFile) or FileExists(infoFile) do
  begin
    destFile := Format('%s/%s.%d%s', [filesDir, baseName, counter, ext]);
    infoFile := Format('%s/%s.%d%s.trashinfo', [infoDir, baseName, counter, ext]);
    Inc(counter);
  end;

  // Move the item into files/
  if not RenameFile(APath, destFile) then
  begin
    if DirectoryExists(APath) then
    begin
      if not CopyDirectoryInternal(APath, destFile) then Exit(False);
      DeletePermanently(APath);
    end
    else
    begin
      if not CopyFileInternal(APath, destFile) then Exit(False);
      DeleteFile(APath);
    end;
  end;

  dtStr := InstantNow().ToLocalDateTime(SystemOffset()).ToString();
  infoContent := '[Trash Info]' + LineEnding +
                 'Path=' + APath + LineEnding +
                 'DeletionDate=' + dtStr + LineEnding;
  try
    FtWriteTextFile(infoFile, infoContent);
    Result := True;
  except
    Result := False;
  end;
end;

function GetTrashItemCount(): Int32;
var
  entries: TList<TDirEntry>;
  fDir: string;
begin
  Result := 0;
  fDir := GetTrashFilesDir();
  if not DirectoryExists(fDir) then Exit;

  try
    entries := ListDirectory(fDir);
  except
    entries := nil;
  end;
  if entries = nil then Exit;
  try
    Result := entries.Count;
  finally
    entries.Free();
  end;
end;

function EmptyTrash(): Boolean;
var
  fDir, iDir: string;
  entries: TList<TDirEntry>;
  i: Int32;
begin
  Result := True;
  fDir := GetTrashFilesDir();
  iDir := GetTrashInfoDir();

  if DirectoryExists(fDir) then
  begin
    try
      entries := ListDirectory(fDir);
    except
      entries := nil;
    end;
    if entries <> nil then
    begin
      try
        for i := 0 to entries.Count - 1 do
          DeletePermanently(fDir + '/' + entries[i].Name);
      finally
        entries.Free();
      end;
    end;
  end;

  if DirectoryExists(iDir) then
  begin
    try
      entries := ListDirectory(iDir);
    except
      entries := nil;
    end;
    if entries <> nil then
    begin
      try
        for i := 0 to entries.Count - 1 do
          DeletePermanently(iDir + '/' + entries[i].Name);
      finally
        entries.Free();
      end;
    end;
  end;
end;

function IsTrashPath(const APath: string): Boolean;
var
  cleanP, trashFiles: string;
begin
  cleanP := CleanPathSlashes(APath);
  trashFiles := CleanPathSlashes(GetTrashFilesDir());
  Result := (cleanP = trashFiles) or StartsStr(trashFiles + '/', cleanP);
end;

function DecodePercentUtf8(const S: string): string;
var
  i, b: Int32;
  hexStr: string;
begin
  Result := '';
  i := 0;
  while i < Length(S) do
  begin
    if (S[i] = Ord('%')) and (i + 2 < Length(S)) then
    begin
      hexStr := Copy(S, i + 1, 2);
      b := StrToIntDef('$' + hexStr, -1);
      if (b >= 0) and (b <= 255) then
      begin
        Result := Result + Chr(b);
        Inc(i, 3);
        Continue;
      end;
    end;
    Result := Result + Chr(S[i]);
    Inc(i);
  end;
end;

function GetTrashInfoOriginalPath(const AInfoFile: string): string;
var
  sl: TList<string>;
  i: Int32;
  content, line, rawPath: string;
  inTrashInfo: Boolean;
begin
  Result := '';
  if not FileExists(AInfoFile) then Exit;

  content := FtReadTextFile(AInfoFile);
  if content = '' then Exit;

  sl := SplitLines(content);
  try
    inTrashInfo := False;
    for i := 0 to sl.Count - 1 do
    begin
      line := TrimRight(sl[i]);
      if line = '[Trash Info]' then
      begin
        inTrashInfo := True;
        Continue;
      end;
      if (Length(line) > 0) and (line[0] = Ord('[')) then
        inTrashInfo := False;
      if inTrashInfo and StartsStr('Path=', line) then
      begin
        rawPath := Copy(line, 5, Length(line) - 5);
        Result := DecodePercentUtf8(rawPath);
        if (Result <> '') and (Result[0] <> Ord('/')) then
          Result := CleanPathSlashes(GetTrashDir()) + '/' + Result;
        Exit;
      end;
    end;
  finally
    sl.Free();
  end;
end;

function RestoreTrashItem(const ATrashedFilePath: string; out ARestoredPath: string): Boolean;
var
  cleanSrc, itemName, infoFile, origPath, origParent, origName, targetDest: string;
begin
  Result := False;
  ARestoredPath := '';
  cleanSrc := CleanPathSlashes(ATrashedFilePath);
  if not FileExists(cleanSrc) and not DirectoryExists(cleanSrc) then Exit;

  itemName := ExtractFileName(cleanSrc);
  infoFile := CleanPathSlashes(GetTrashInfoDir()) + '/' + itemName + '.trashinfo';

  origPath := GetTrashInfoOriginalPath(infoFile);
  if origPath = '' then
    origPath := CleanPathSlashes(GetHomeDir()) + '/' + itemName;

  origParent := ExtractFileDir(CleanPathSlashes(origPath));
  if origParent = '' then
    origParent := '/';
  origName := ExtractFileName(CleanPathSlashes(origPath));
  if origName = '' then
    origName := itemName;

  if not DirectoryExists(origParent) then
  begin
    if not ForceDirectories(origParent) then Exit(False);
  end;

  if FileExists(origPath) or DirectoryExists(origPath) then
    targetDest := MakeUniqueDestination(origParent, origName)
  else
    targetDest := CleanPathSlashes(origParent) + '/' + origName;

  if not RenameFile(cleanSrc, targetDest) then
  begin
    if DirectoryExists(cleanSrc) then
    begin
      if not CopyDirectoryInternal(cleanSrc, targetDest) then Exit(False);
      DeletePermanently(cleanSrc);
    end
    else
    begin
      if not CopyFileInternal(cleanSrc, targetDest) then Exit(False);
      DeleteFile(cleanSrc);
    end;
  end;

  if FileExists(infoFile) then
    DeleteFile(infoFile);

  ARestoredPath := targetDest;
  Result := True;
end;

function RestoreTrashItems(const APaths: array of string): Int32;
var
  i: Int32;
  restored: string;
begin
  Result := 0;
  for i := 0 to High(APaths) do
  begin
    if RestoreTrashItem(APaths[i], restored) then
      Inc(Result);
  end;
end;

function AreSameFilesystem(const APathA, APathB: string): Boolean;
var
  pA, pB, parent: string;
  stA, stB: TLinuxStatBuf;
begin
  Result := False;
  pA := CleanPathSlashes(APathA);
  pB := CleanPathSlashes(APathB);

  while (pA <> '') and (c_stat(PChar(pA), @stA[0]) <> 0) do
  begin
    parent := ExtractFileDir(pA);
    if parent = pA then Break;
    pA := parent;
  end;
  while (pB <> '') and (c_stat(PChar(pB), @stB[0]) <> 0) do
  begin
    parent := ExtractFileDir(pB);
    if parent = pB then Break;
    pB := parent;
  end;

  if (c_stat(PChar(pA), @stA[0]) = 0) and (c_stat(PChar(pB), @stB[0]) = 0) then
    Result := (PUInt64(@stA[0])^ = PUInt64(@stB[0])^);
end;

function CreateSymlink(const ATargetPath, ADestDir: string; out ALinkPath: string): Boolean;
var
  cleanTarget, cleanDest, linkName: string;
begin
  Result := False;
  ALinkPath := '';
  cleanTarget := CleanPathSlashes(ATargetPath);
  cleanDest := CleanPathSlashes(ADestDir);
  if not DirectoryExists(cleanDest) then Exit;

  linkName := ExtractFileName(cleanTarget);
  if linkName = '' then Exit;

  ALinkPath := cleanDest + '/' + linkName;
  if FileExists(ALinkPath) or DirectoryExists(ALinkPath) then
    ALinkPath := MakeUniqueDestination(cleanDest, linkName);

  try
    IO.Files.CreateSymlink(cleanTarget, ALinkPath);
    Result := True;
  except
    Result := False;
  end;
end;

function CopyOrMoveItemSync(const ASrcPath, ADestDir: string; AMove: Boolean): Boolean;
var
  cleanSrc, cleanDest, itemName, targetDest: string;
begin
  Result := False;
  cleanSrc := CleanPathSlashes(ASrcPath);
  cleanDest := CleanPathSlashes(ADestDir);
  if not DirectoryExists(cleanDest) then Exit;
  if not FileExists(cleanSrc) and not DirectoryExists(cleanSrc) then Exit;

  itemName := ExtractFileName(cleanSrc);
  if (cleanDest = CleanPathSlashes(ExtractFileDir(cleanSrc))) and AMove then
    Exit(False);

  targetDest := cleanDest + '/' + itemName;
  if FileExists(targetDest) or DirectoryExists(targetDest) then
    targetDest := MakeUniqueDestination(cleanDest, itemName);

  if AMove then
  begin
    if RenameFile(cleanSrc, targetDest) then
      Exit(True);
    if DirectoryExists(cleanSrc) then
    begin
      if CopyDirectoryInternal(cleanSrc, targetDest) then
      begin
        DeletePermanently(cleanSrc);
        Result := True;
      end;
    end
    else
    begin
      if CopyFileInternal(cleanSrc, targetDest) then
      begin
        DeleteFile(cleanSrc);
        Result := True;
      end;
    end;
  end
  else
  begin
    if DirectoryExists(cleanSrc) then
      Result := CopyDirectoryInternal(cleanSrc, targetDest)
    else
      Result := CopyFileInternal(cleanSrc, targetDest);
  end;
end;

function PasteClipboard(const ADestDir: string): Int32;
var
  paths: TStringArray;
  isCut: Boolean;
  i: Int32;
  src, fileName, targetDest: string;
begin
  Result := 0;
  if not DirectoryExists(ADestDir) then Exit;
  if not GetFileClipboard(paths, isCut) then Exit;

  for i := 0 to High(paths) do
  begin
    src := paths[i];
    if not FileExists(src) and not DirectoryExists(src) then Continue;

    fileName := ExtractFileName(src);
    targetDest := MakeUniqueDestination(ADestDir, fileName);

    if isCut then
    begin
      if RenameFile(src, targetDest) then
        Inc(Result)
      else if DirectoryExists(src) then
      begin
        if CopyDirectoryInternal(src, targetDest) then
        begin
          DeletePermanently(src);
          Inc(Result);
        end;
      end
      else if CopyFileInternal(src, targetDest) then
      begin
        DeleteFile(src);
        Inc(Result);
      end;
    end
    else
    begin
      if DirectoryExists(src) then
      begin
        if CopyDirectoryInternal(src, targetDest) then
          Inc(Result);
      end
      else if CopyFileInternal(src, targetDest) then
        Inc(Result);
    end;
  end;

  if isCut and (Result > 0) then
    FtApp().ClipboardText := '';
end;

function TransferItemsAsync(const AOpType: string; const ASources: array of string;
                            const ADestDir: string; const ACollision: string;
                            out AJobId: string; AClient: TFileOpsIpcClient = nil): Boolean;
var
  client: TFileOpsIpcClient;
  ownsClient: Boolean;
begin
  AJobId := '';
  Result := False;
  if Length(ASources) = 0 then Exit;

  if AClient <> nil then
  begin
    client := AClient;
    ownsClient := False;
  end
  else
  begin
    client := TFileOpsIpcClient.Create();
    ownsClient := True;
  end;

  try
    if client.EnsureServerRunning() then
    begin
      AJobId := client.EnqueueOperation(AOpType, ASources, ADestDir, ACollision);
      Result := (AJobId <> '');
    end;
  finally
    if ownsClient then
      client.Free();
  end;
end;

function PasteClipboardAsync(const ADestDir: string; out AJobId: string; AClient: TFileOpsIpcClient = nil): Boolean;
var
  paths: TStringArray;
  isCut: Boolean;
  opType: string;
  i: Int32;
  srcArr: array of string;
begin
  AJobId := '';
  Result := False;
  if not DirectoryExists(ADestDir) then Exit;
  if not GetFileClipboard(paths, isCut) then Exit;
  if Length(paths) = 0 then Exit;

  if isCut then
    opType := 'move'
  else
    opType := 'copy';

  SetLength(srcArr, Length(paths));
  for i := 0 to Length(paths) - 1 do
    srcArr[i] := paths[i];

  Result := TransferItemsAsync(opType, srcArr, ADestDir, 'prompt', AJobId, AClient);
  if Result and isCut then
    FtApp().ClipboardText := '';
end;

function TrashItemsAsync(const APaths: array of string; out AJobId: string; AClient: TFileOpsIpcClient = nil): Boolean;
begin
  Result := TransferItemsAsync('trash', APaths, '', 'skip', AJobId, AClient);
end;

function DeleteItemsAsync(const APaths: array of string; out AJobId: string; AClient: TFileOpsIpcClient = nil): Boolean;
begin
  Result := TransferItemsAsync('delete', APaths, '', 'skip', AJobId, AClient);
end;

function RunShellCommand(const ACmd: string; out AOutput: string): Boolean;
var
  res: TProcessOutput;
begin
  AOutput := '';
  try
    res := RunProcess('/bin/sh', ['-c', ACmd], '');
    AOutput := Trim(res.Output);
    Result := (res.ExitCode = 0);
  except
    AOutput := '';
    Result := False;
  end;
end;

function ExtractLsblkVal(const Line, Key: string): string;
var
  kStr: string;
  p, pStart, pEnd: Int32;
begin
  Result := '';
  kStr := Key + '="';
  p := Pos(kStr, Line);
  if p < 0 then Exit;
  pStart := p + Length(kStr);
  pEnd := pStart;
  while (pEnd < Length(Line)) and (Line[pEnd] <> Ord('"')) do
  begin
    if (Line[pEnd] = Ord('\')) and (pEnd + 1 < Length(Line)) then
      Inc(pEnd);
    Inc(pEnd);
  end;
  Result := Copy(Line, pStart, pEnd - pStart);
  Result := ReplaceAll(Result, '\x20', ' ');
  Result := ReplaceAll(Result, '\"', '"');
  Result := ReplaceAll(Result, '\\', '\');
end;

function GetStorageDevices(): TStorageDeviceArray;
var
  devList: TStorageDeviceArray;
  outputStr, mountsStr, line, lType, lName, lPath, lFsType, lSize, lMount, lLabel, lRm, lModel: string;
  curDiskModel, curDiskName: string;
  curDiskRm: Boolean;
  lines: TList<string>;
  i, count: Int32;
  spacePos: Int32;
  dev, sub, mnt: string;

  procedure AppendDevice(const AName, ADevPath, AMountPoint, ALabel, AFsType, ASize, AModel: string; AIsRemovable: Boolean);
  begin
    Inc(count);
    SetLength(devList, count);
    devList[count - 1].Name := AName;
    devList[count - 1].DevPath := ADevPath;
    devList[count - 1].MountPoint := AMountPoint;
    devList[count - 1].VolumeLabel := ALabel;
    devList[count - 1].FsType := AFsType;
    devList[count - 1].SizeStr := ASize;
    devList[count - 1].Model := AModel;
    devList[count - 1].IsRemovable := AIsRemovable;
  end;

  function AlreadyHasPath(const APath: string): Boolean;
  var
    k: Int32;
  begin
    Result := False;
    for k := 0 to count - 1 do
    begin
      if (devList[k].DevPath = APath) or
         ((APath <> '') and (devList[k].MountPoint = APath)) then
        Exit(True);
    end;
  end;

  function DecodeMountEscape(const S: string): string;
  begin
    Result := ReplaceAll(S, '\040', ' ');
    Result := ReplaceAll(Result, '\011', #9);
    Result := ReplaceAll(Result, '\012', #10);
    Result := ReplaceAll(Result, '\134', '\');
  end;

begin
  devList := nil;
  count := 0;
  curDiskModel := '';
  curDiskName := '';
  curDiskRm := False;

  if RunShellCommand('lsblk -P -o NAME,PATH,TYPE,FSTYPE,SIZE,MOUNTPOINT,LABEL,RM,MODEL 2>/dev/null', outputStr) and (outputStr <> '') then
  begin
    lines := SplitLines(outputStr);
    try
      for i := 0 to lines.Count - 1 do
      begin
        line := Trim(lines[i]);
        if line = '' then Continue;

        lType := ExtractLsblkVal(line, 'TYPE');
        lName := ExtractLsblkVal(line, 'NAME');
        lPath := ExtractLsblkVal(line, 'PATH');
        lFsType := LowerCase(ExtractLsblkVal(line, 'FSTYPE'));
        lSize := ExtractLsblkVal(line, 'SIZE');
        lMount := ExtractLsblkVal(line, 'MOUNTPOINT');
        lLabel := ExtractLsblkVal(line, 'LABEL');
        lRm := ExtractLsblkVal(line, 'RM');
        lModel := ExtractLsblkVal(line, 'MODEL');

        if lType = 'disk' then
        begin
          curDiskName := lName;
          curDiskModel := lModel;
          curDiskRm := (lRm = '1');

          if (lFsType <> '') and (lFsType <> 'swap') and (lMount <> '/') and (lMount <> '/boot') and (lMount <> '/boot/efi') then
            AppendDevice(lName, lPath, lMount, lLabel, lFsType, lSize, curDiskModel, curDiskRm);
        end
        else if lType = 'part' then
        begin
          if (lFsType = '') or (lFsType = 'swap') then Continue;
          if lMount = '/' then Continue;
          if (lMount = '/boot') or (lMount = '/boot/efi') then Continue;
          if (lFsType = 'vfat') and (Pos('EFI', UpperCase(lLabel)) >= 0) then Continue;
          if lLabel = 'VTOYEFI' then Continue;

          AppendDevice(lName, lPath, lMount, lLabel, lFsType, lSize, curDiskModel, curDiskRm);
        end;
      end;
    finally
      lines.Free();
    end;
  end;

  // Supplementary / fallback: scan /proc/mounts for mountpoints under /media, /run/media, /mnt
  if FileExists('/proc/mounts') then
  begin
    mountsStr := FtReadTextFile('/proc/mounts');
    if mountsStr <> '' then
    begin
      lines := SplitLines(mountsStr);
      try
        for i := 0 to lines.Count - 1 do
        begin
          line := Trim(lines[i]);
          if line = '' then Continue;
          spacePos := Pos(' ', line);
          if spacePos < 0 then Continue;
          dev := Copy(line, 0, spacePos);
          sub := Trim(Copy(line, spacePos + 1, Length(line) - spacePos - 1));
          spacePos := Pos(' ', sub);
          if spacePos < 0 then Continue;
          mnt := DecodeMountEscape(Copy(sub, 0, spacePos));

          if StartsStr('/media/', mnt) or StartsStr('/run/media/', mnt) or StartsStr('/mnt/', mnt) then
          begin
            if not AlreadyHasPath(mnt) and not AlreadyHasPath(dev) and DirectoryExists(mnt) then
            begin
              lLabel := ExtractFileName(mnt);
              if lLabel = '' then lLabel := mnt;
              AppendDevice(ExtractFileName(dev), dev, mnt, lLabel, '', '', '', True);
            end;
          end;
        end;
      finally
        lines.Free();
      end;
    end;
  end;

  Result := devList;
end;

function MountBlockDevice(const ADevPath: string; out AMountPath: string): Boolean;
var
  outputStr: string;
  atPos: Int32;
begin
  Result := False;
  AMountPath := '';
  if not StartsStr('/dev/', ADevPath) then Exit;

  if not RunShellCommand('udisksctl mount -b "' + ADevPath + '" 2>&1', outputStr) then
  begin
    atPos := Pos('already mounted at', outputStr);
    if atPos >= 0 then
      outputStr := Copy(outputStr, atPos + Length('already mounted at'), Length(outputStr) - atPos - Length('already mounted at'))
    else
      Exit(False);
  end;

  atPos := Pos('already mounted at', outputStr);
  if atPos >= 0 then
    AMountPath := Trim(Copy(outputStr, atPos + Length('already mounted at'), Length(outputStr) - atPos - Length('already mounted at')))
  else
  begin
    atPos := Pos(' at ', outputStr);
    if atPos >= 0 then
      AMountPath := Trim(Copy(outputStr, atPos + 4, Length(outputStr) - atPos - 4))
    else
      Exit(False);
  end;

  if (Length(AMountPath) > 0) and (AMountPath[Length(AMountPath) - 1] = Ord('.')) then
    Delete(AMountPath, Length(AMountPath) - 1, 1);
  if (Length(AMountPath) >= 2) and
     ((AMountPath[0] = Ord('`')) or (AMountPath[0] = Ord('''')) or (AMountPath[0] = Ord('"'))) then
  begin
    Delete(AMountPath, 0, 1);
    if (Length(AMountPath) > 0) and
       ((AMountPath[Length(AMountPath) - 1] = Ord('''')) or (AMountPath[Length(AMountPath) - 1] = Ord('"'))) then
      Delete(AMountPath, Length(AMountPath) - 1, 1);
  end;

  Result := (AMountPath <> '') and DirectoryExists(AMountPath);
end;

end.
