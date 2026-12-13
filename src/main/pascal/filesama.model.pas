// filesama.model.pas — filesystem directory model and item abstraction
// Copyright (c) 2026 Dio Affriza — SPDX-License-Identifier: MPL-2.0

unit FileSama.Model;

interface

uses
  Classes, SysUtils, DateUtils, Generics.Collections, IO.Files;

type
  TFileItem = class
  public
    Name: string;
    FullPath: string;
    Size: Int64;
    SizeFormatted: string;
    IsDirectory: Boolean;
    IsSymlink: Boolean;
    MimeType: string;
    TypeDescription: string;
    ModTime: TDateTime;
    ModTimeFormatted: string;
    MTime: Int64;
    Permissions: string;
    IsHidden: Boolean;
    IconName: string;
  end;

  TDirectoryModel = class
  private
    FCurrentPath: string;
    FItems: TList<TFileItem>;
    FShowHidden: Boolean;
    FSortColumn: Int32;
    FSortAscending: Boolean;

    function  GetCount(): Int32;
    function  GetItem(AIndex: Int32): TFileItem;
    procedure QuickSort(L, R: Int32);
    function  CompareItems(A, B: TFileItem): Int32;
    function  FormatPermissions(AMode: Int32): string;
    function  FormatModTime(AMillis: Int64; out ADateTime: TDateTime): string;
    function  BuildFileItem(const AEntry: TDirEntry; const ADirPath, ADisplayName: string): TFileItem;
  public
    constructor Create();
    destructor Destroy(); override;

    procedure Clear();
    procedure ScanDirectory(const APath: string);
    procedure SearchRecursive(const ARootPath, AQuery: string; AMaxDepth: Int32 = 5);
    procedure Sort(AColumn: Int32; AAscending: Boolean);

    function FormatFileSize(Bytes: Int64): string;
    function DetectMimeType(const AFileName: string; AIsDir: Boolean): string;
    function GetTypeDescription(const AFileName: string; AIsDir: Boolean): string;
    function GetIconName(const AFileName: string; AIsDir: Boolean): string;

    property CurrentPath: string read FCurrentPath write FCurrentPath;
    property Count: Int32 read GetCount;
    property Items[AIndex: Int32]: TFileItem read GetItem; default;
    property ShowHidden: Boolean read FShowHidden write FShowHidden;
    property SortColumn: Int32 read FSortColumn write FSortColumn;
    property SortAscending: Boolean read FSortAscending write FSortAscending;
  end;

function GetFileItemIconName(const AFileName: string; AIsDir: Boolean): string;

implementation

// -----------------------------------------------------------------------------
// TDirectoryModel
// -----------------------------------------------------------------------------

constructor TDirectoryModel.Create();
begin
  inherited Create();
  FItems := TList<TFileItem>.Create();
  FCurrentPath := '';
  FShowHidden := False;
  FSortColumn := 0;
  FSortAscending := True;
end;

destructor TDirectoryModel.Destroy();
begin
  Clear();
  FItems.Free();
  inherited Destroy();
end;

procedure TDirectoryModel.Clear();
begin
  FItems.Clear();
end;

function TDirectoryModel.GetCount(): Int32;
begin
  Result := FItems.Count;
end;

function TDirectoryModel.GetItem(AIndex: Int32): TFileItem;
begin
  if (AIndex >= 0) and (AIndex < FItems.Count) then
    Result := FItems[AIndex]
  else
    Result := nil;
end;

function TDirectoryModel.FormatFileSize(Bytes: Int64): string;
const
  KB = 1024;
  MB = 1024 * KB;
  GB = 1024 * MB;
begin
  if Bytes < 0 then
    Result := '--'
  else if Bytes < KB then
    Result := Format('%d B', [Bytes])
  else if Bytes < MB then
    Result := Format('%.1f KB', [Bytes / KB])
  else if Bytes < GB then
    Result := Format('%.1f MB', [Bytes / MB])
  else
    Result := Format('%.2f GB', [Bytes / GB]);
end;

function TDirectoryModel.FormatPermissions(AMode: Int32): string;
  function PermChar(AMask: Int32; const ACh: string): string;
  begin
    if (AMode and AMask) <> 0 then
      Result := ACh
    else
      Result := '-';
  end;
begin
  Result :=
    PermChar($0100, 'r') + PermChar($0080, 'w') + PermChar($0040, 'x') +
    PermChar($0020, 'r') + PermChar($0010, 'w') + PermChar($0008, 'x') +
    PermChar($0004, 'r') + PermChar($0002, 'w') + PermChar($0001, 'x');
end;

function TDirectoryModel.FormatModTime(AMillis: Int64; out ADateTime: TDateTime): string;
begin
  ADateTime := MakeInstantUnixMillis(AMillis).ToLocalDateTime(SystemOffset());
  Result := Format('%.4d-%.2d-%.2d %.2d:%.2d', [
    ADateTime.Date.Year, ADateTime.Date.Month, ADateTime.Date.Day,
    ADateTime.Time.Hour, ADateTime.Time.Minute
  ]);
end;

function GetFileItemIconName(const AFileName: string; AIsDir: Boolean): string;
var
  ext: string;
begin
  if AIsDir then Exit('folder');

  ext := LowerCase(ExtractFileExt(AFileName));
  if (ext <> '') and (ext[0] = Ord('.')) then
    Delete(ext, 0, 1);

  // 1. Image
  if (ext = 'png') or (ext = 'jpg') or (ext = 'jpeg') or (ext = 'bmp') or
     (ext = 'svg') or (ext = 'gif') or (ext = 'webp') or (ext = 'ico') or
     (ext = 'tiff') or (ext = 'tif') or (ext = 'avif') or (ext = 'heic') or
     (ext = 'raw') or (ext = 'cr2') or (ext = 'nef') or (ext = 'psd') then
    Exit('file-image');

  // 2. PDF
  if ext = 'pdf' then
    Exit('file-pdf');

  // 3. Plain Text & Markdown
  if (ext = 'txt') or (ext = 'md') or (ext = 'markdown') or (ext = 'rst') or
     (ext = 'log') or (ext = 'nfo') or (ext = 'tex') or (ext = 'me') or
     (ext = 'man') or (ext = '1') or (ext = 'asc') then
    Exit('file-text');

  // 4. Word Documents
  if (ext = 'doc') or (ext = 'docx') or (ext = 'odt') or (ext = 'rtf') or
     (ext = 'pages') or (ext = 'wps') or (ext = 'wpd') or (ext = 'dot') or
     (ext = 'dotx') then
    Exit('file-document');

  // 5. Spreadsheets
  if (ext = 'xls') or (ext = 'xlsx') or (ext = 'ods') or (ext = 'csv') or
     (ext = 'tsv') or (ext = 'numbers') or (ext = 'xlt') or (ext = 'xltx') or
     (ext = 'xlsm') then
    Exit('file-spreadsheet');

  // 6. Presentations
  if (ext = 'ppt') or (ext = 'pptx') or (ext = 'odp') or (ext = 'key') or
     (ext = 'pot') or (ext = 'potx') or (ext = 'pps') or (ext = 'ppsx') then
    Exit('file-presentation');

  // 7. Source Code & Data Formats
  if (ext = 'pas') or (ext = 'pp') or (ext = 'inc') or (ext = 'lpr') or
     (ext = 'c') or (ext = 'h') or (ext = 'cpp') or (ext = 'hpp') or
     (ext = 'cc') or (ext = 'cxx') or (ext = 'rs') or (ext = 'go') or
     (ext = 'py') or (ext = 'pyw') or (ext = 'java') or (ext = 'kt') or
     (ext = 'cs') or (ext = 'swift') or (ext = 'lua') or (ext = 'pl') or
     (ext = 'pm') or (ext = 'php') or (ext = 'rb') or (ext = 'js') or
     (ext = 'mjs') or (ext = 'cjs') or (ext = 'ts') or (ext = 'tsx') or
     (ext = 'jsx') or (ext = 'html') or (ext = 'htm') or (ext = 'xhtml') or
     (ext = 'css') or (ext = 'scss') or (ext = 'sass') or (ext = 'less') or
     (ext = 'xml') or (ext = 'json') or (ext = 'yaml') or (ext = 'yml') or
     (ext = 'toml') or (ext = 'sql') or (ext = 'ftml') or (ext = 'graphql') or
     (ext = 'asm') or (ext = 's') or (ext = 'diff') or (ext = 'patch') then
    Exit('file-code');

  // 8. Audio
  if (ext = 'mp3') or (ext = 'wav') or (ext = 'flac') or (ext = 'ogg') or
     (ext = 'm4a') or (ext = 'aac') or (ext = 'wma') or (ext = 'opus') or
     (ext = 'aiff') or (ext = 'aif') or (ext = 'mid') or (ext = 'midi') then
    Exit('file-audio');

  // 9. Video
  if (ext = 'mp4') or (ext = 'mkv') or (ext = 'avi') or (ext = 'mov') or
     (ext = 'wmv') or (ext = 'flv') or (ext = 'webm') or (ext = 'm4v') or
     (ext = 'mpg') or (ext = 'mpeg') or (ext = '3gp') or (ext = 'ogv') then
    Exit('file-video');

  // 10. Archives
  if (ext = 'zip') or (ext = 'tar') or (ext = 'gz') or (ext = 'bz2') or
     (ext = 'xz') or (ext = '7z') or (ext = 'rar') or (ext = 'zst') or
     (ext = 'tgz') or (ext = 'tbz2') or (ext = 'txz') or (ext = 'cab') or
     (ext = 'cpio') or (ext = 'ar') or (ext = 'z') then
    Exit('file-archive');

  // 11. Packages & Installers
  if (ext = 'deb') or (ext = 'rpm') or (ext = 'apk') or (ext = 'flatpakref') or
     (ext = 'flatpak') or (ext = 'snap') or (ext = 'pkg') or (ext = 'msi') then
    Exit('file-package');

  // 12. Executables & Scripts
  if (ext = 'sh') or (ext = 'bash') or (ext = 'zsh') or (ext = 'exe') or
     (ext = 'bin') or (ext = 'elf') or (ext = 'appimage') or (ext = 'run') or
     (ext = 'out') or (ext = 'cmd') or (ext = 'bat') or (ext = 'com') then
    Exit('file-executable');

  // 13. Fonts
  if (ext = 'ttf') or (ext = 'otf') or (ext = 'woff') or (ext = 'woff2') or
     (ext = 'ttc') or (ext = 'fon') or (ext = 'eot') then
    Exit('file-font');

  // 14. Disk Images
  if (ext = 'iso') or (ext = 'img') or (ext = 'dmg') or (ext = 'qcow2') or
     (ext = 'vdi') or (ext = 'vmdk') then
    Exit('file-disk-image');

  // Default fallback
  Result := 'file';
end;

function TDirectoryModel.GetIconName(const AFileName: string; AIsDir: Boolean): string;
begin
  Result := GetFileItemIconName(AFileName, AIsDir);
end;

function TDirectoryModel.DetectMimeType(const AFileName: string; AIsDir: Boolean): string;
var
  ext: string;
begin
  if AIsDir then
    Exit('inode/directory');

  ext := LowerCase(ExtractFileExt(AFileName));
  if (ext = '.txt') or (ext = '.md') or (ext = '.log') then
    Result := 'text/plain'
  else if (ext = '.pas') or (ext = '.pp') or (ext = '.inc') then
    Result := 'text/x-pascal'
  else if (ext = '.c') or (ext = '.h') then
    Result := 'text/x-c'
  else if (ext = '.ftml') or (ext = '.xml') or (ext = '.html') or (ext = '.htm') then
    Result := 'text/html'
  else if (ext = '.json') or (ext = '.js') or (ext = '.ts') then
    Result := 'application/json'
  else if (ext = '.png') then
    Result := 'image/png'
  else if (ext = '.jpg') or (ext = '.jpeg') then
    Result := 'image/jpeg'
  else if (ext = '.svg') then
    Result := 'image/svg+xml'
  else if (ext = '.gif') then
    Result := 'image/gif'
  else if (ext = '.webp') then
    Result := 'image/webp'
  else if (ext = '.pdf') then
    Result := 'application/pdf'
  else if (ext = '.doc') or (ext = '.docx') then
    Result := 'application/vnd.openxmlformats-officedocument.wordprocessingml.document'
  else if (ext = '.odt') or (ext = '.rtf') then
    Result := 'application/vnd.oasis.opendocument.text'
  else if (ext = '.xls') or (ext = '.xlsx') then
    Result := 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'
  else if (ext = '.ods') then
    Result := 'application/vnd.oasis.opendocument.spreadsheet'
  else if (ext = '.csv') then
    Result := 'text/csv'
  else if (ext = '.tsv') then
    Result := 'text/tab-separated-values'
  else if (ext = '.ppt') or (ext = '.pptx') then
    Result := 'application/vnd.openxmlformats-officedocument.presentationml.presentation'
  else if (ext = '.odp') then
    Result := 'application/vnd.oasis.opendocument.presentation'
  else if (ext = '.mp3') then
    Result := 'audio/mpeg'
  else if (ext = '.wav') then
    Result := 'audio/wav'
  else if (ext = '.flac') then
    Result := 'audio/flac'
  else if (ext = '.ogg') or (ext = '.opus') then
    Result := 'audio/ogg'
  else if (ext = '.m4a') or (ext = '.aac') then
    Result := 'audio/aac'
  else if (ext = '.mp4') then
    Result := 'video/mp4'
  else if (ext = '.mkv') then
    Result := 'video/x-matroska'
  else if (ext = '.avi') then
    Result := 'video/x-msvideo'
  else if (ext = '.mov') then
    Result := 'video/quicktime'
  else if (ext = '.webm') then
    Result := 'video/webm'
  else if (ext = '.tar') or (ext = '.gz') or (ext = '.zip') or (ext = '.xz') or (ext = '.7z') or (ext = '.bz2') then
    Result := 'application/zip'
  else if (ext = '.deb') then
    Result := 'application/vnd.debian.binary-package'
  else if (ext = '.rpm') then
    Result := 'application/x-rpm'
  else if (ext = '.sh') or (ext = '.bash') or (ext = '.zsh') then
    Result := 'application/x-shellscript'
  else if (ext = '.ttf') or (ext = '.otf') then
    Result := 'font/ttf'
  else if (ext = '.woff') or (ext = '.woff2') then
    Result := 'font/woff'
  else if (ext = '.iso') or (ext = '.img') then
    Result := 'application/x-iso9660-image'
  else
    Result := 'application/octet-stream';
end;

function TDirectoryModel.GetTypeDescription(const AFileName: string; AIsDir: Boolean): string;
var
  ext: string;
begin
  if AIsDir then
    Exit('Folder');

  ext := LowerCase(ExtractFileExt(AFileName));
  if (ext = '.txt') or (ext = '.log') then
    Result := 'Plain Text'
  else if (ext = '.md') then
    Result := 'Markdown Document'
  else if (ext = '.pas') or (ext = '.pp') or (ext = '.inc') then
    Result := 'Pascal Source'
  else if (ext = '.c') or (ext = '.h') then
    Result := 'C Source'
  else if (ext = '.cpp') or (ext = '.hpp') or (ext = '.cc') then
    Result := 'C++ Source'
  else if (ext = '.rs') then
    Result := 'Rust Source'
  else if (ext = '.py') then
    Result := 'Python Script'
  else if (ext = '.ftml') then
    Result := 'Floria Markup'
  else if (ext = '.xml') then
    Result := 'XML Document'
  else if (ext = '.html') or (ext = '.htm') then
    Result := 'HTML Document'
  else if (ext = '.css') then
    Result := 'CSS Stylesheet'
  else if (ext = '.json') then
    Result := 'JSON Document'
  else if (ext = '.js') or (ext = '.ts') then
    Result := 'JavaScript/TypeScript File'
  else if (ext = '.png') then
    Result := 'PNG Image'
  else if (ext = '.jpg') or (ext = '.jpeg') then
    Result := 'JPEG Image'
  else if (ext = '.svg') then
    Result := 'SVG Vector Image'
  else if (ext = '.webp') then
    Result := 'WebP Image'
  else if (ext = '.gif') then
    Result := 'GIF Image'
  else if (ext = '.pdf') then
    Result := 'PDF Document'
  else if (ext = '.doc') or (ext = '.docx') or (ext = '.odt') or (ext = '.rtf') then
    Result := 'Word Document'
  else if (ext = '.xls') or (ext = '.xlsx') or (ext = '.ods') or (ext = '.csv') or (ext = '.tsv') then
    Result := 'Spreadsheet'
  else if (ext = '.ppt') or (ext = '.pptx') or (ext = '.odp') or (ext = '.key') then
    Result := 'Presentation'
  else if (ext = '.mp3') or (ext = '.wav') or (ext = '.flac') or (ext = '.ogg') or (ext = '.m4a') or (ext = '.aac') then
    Result := 'Audio Track'
  else if (ext = '.mp4') or (ext = '.mkv') or (ext = '.avi') or (ext = '.mov') or (ext = '.webm') or (ext = '.wmv') then
    Result := 'Video Clip'
  else if (ext = '.zip') or (ext = '.tar') or (ext = '.gz') or (ext = '.xz') or (ext = '.7z') or (ext = '.bz2') then
    Result := 'Archive'
  else if (ext = '.deb') or (ext = '.rpm') or (ext = '.apk') or (ext = '.pkg') then
    Result := 'Software Package'
  else if (ext = '.sh') or (ext = '.bash') or (ext = '.zsh') then
    Result := 'Shell Script'
  else if (ext = '.exe') or (ext = '.bin') or (ext = '.elf') or (ext = '.appimage') then
    Result := 'Executable Program'
  else if (ext = '.ttf') or (ext = '.otf') or (ext = '.woff') or (ext = '.woff2') then
    Result := 'Font File'
  else if (ext = '.iso') or (ext = '.img') or (ext = '.dmg') then
    Result := 'Disk Image'
  else if (ext = '.so') then
    Result := 'Shared Library'
  else
    Result := 'File';
end;

function TDirectoryModel.BuildFileItem(const AEntry: TDirEntry; const ADirPath, ADisplayName: string): TFileItem;
var
  full: string;
  dt: TDateTime;
begin
  full := IncludeTrailingPathDelimiter(ADirPath) + AEntry.Name;
  Result := TFileItem.Create();
  Result.Name := ADisplayName;
  Result.FullPath := full;
  Result.IsDirectory := (AEntry.Kind = fkDirectory);
  Result.IsSymlink := (AEntry.Kind = fkSymlink);
  Result.IsHidden := (Length(AEntry.Name) > 0) and (AEntry.Name[0] = Ord('.'));
  Result.Size := AEntry.Size;
  Result.Permissions := FormatPermissions(AEntry.Permissions);
  Result.MTime := AEntry.ModifiedMillis div 1000;
  Result.ModTimeFormatted := FormatModTime(AEntry.ModifiedMillis, dt);
  Result.ModTime := dt;
  Result.MimeType := DetectMimeType(AEntry.Name, Result.IsDirectory);
  Result.TypeDescription := GetTypeDescription(AEntry.Name, Result.IsDirectory);
  Result.IconName := GetFileItemIconName(AEntry.Name, Result.IsDirectory);

  if Result.IsDirectory then
    Result.SizeFormatted := '--'
  else
    Result.SizeFormatted := FormatFileSize(Result.Size);
end;

procedure TDirectoryModel.ScanDirectory(const APath: string);
var
  resolved: string;
  entries: TList<TDirEntry>;
  i: Int32;
  entry: TDirEntry;
begin
  Clear();

  resolved := ExpandFileName(APath);
  if not DirectoryExists(resolved) then Exit;

  FCurrentPath := resolved;

  try
    entries := ListDirectory(resolved);
  except
    entries := nil;
  end;
  if entries = nil then Exit;

  try
    for i := 0 to entries.Count - 1 do
    begin
      entry := entries[i];
      if not FShowHidden and (Length(entry.Name) > 0) and (entry.Name[0] = Ord('.')) then
        Continue;
      FItems.Add(BuildFileItem(entry, resolved, entry.Name));
    end;
  finally
    entries.Free();
  end;

  Sort(FSortColumn, FSortAscending);
end;

procedure TDirectoryModel.SearchRecursive(const ARootPath, AQuery: string; AMaxDepth: Int32);
var
  resolved, queryLower: string;

  procedure Recurse(const ADir: string; CurrentDepth: Int32);
  var
    entries: TList<TDirEntry>;
    entry: TDirEntry;
    i: Int32;
    full, relName: string;
    matches: Boolean;
  begin
    if CurrentDepth > AMaxDepth then Exit;

    try
      entries := ListDirectory(ADir);
    except
      entries := nil;
    end;
    if entries = nil then Exit;

    try
      for i := 0 to entries.Count - 1 do
      begin
        entry := entries[i];
        if not FShowHidden and (Length(entry.Name) > 0) and (entry.Name[0] = Ord('.')) then
          Continue;

        full := IncludeTrailingPathDelimiter(ADir) + entry.Name;
        matches := (queryLower = '') or (Pos(queryLower, LowerCase(entry.Name)) >= 0);

        if matches then
        begin
          relName := Copy(full, Length(resolved), Length(full) - Length(resolved));
          if (Length(relName) > 0) and (relName[0] = Ord('/')) then
            relName := Copy(relName, 1, Length(relName) - 1);
          FItems.Add(BuildFileItem(entry, ADir, relName));
        end;

        if entry.Kind = fkDirectory then
          Recurse(full, CurrentDepth + 1);
      end;
    finally
      entries.Free();
    end;
  end;

begin
  Clear();
  resolved := ExpandFileName(ARootPath);
  if not DirectoryExists(resolved) then Exit;

  FCurrentPath := resolved;
  queryLower := LowerCase(Trim(AQuery));

  Recurse(resolved, 1);
  Sort(FSortColumn, FSortAscending);
end;

function TDirectoryModel.CompareItems(A, B: TFileItem): Int32;
var
  res: Int32;
begin
  // Folders always precede regular files
  if A.IsDirectory and not B.IsDirectory then
    Exit(-1);
  if not A.IsDirectory and B.IsDirectory then
    Exit(1);

  case FSortColumn of
    1: // Size
      begin
        if A.Size < B.Size then res := -1
        else if A.Size > B.Size then res := 1
        else res := CompareText(A.Name, B.Name);
      end;
    2: // ModTime
      begin
        if A.MTime < B.MTime then res := -1
        else if A.MTime > B.MTime then res := 1
        else res := CompareText(A.Name, B.Name);
      end;
    3: // Type
      begin
        res := CompareText(A.TypeDescription, B.TypeDescription);
        if res = 0 then
          res := CompareText(A.Name, B.Name);
      end;
    else // Name
      res := CompareText(A.Name, B.Name);
  end;

  if not FSortAscending then
    res := -res;

  Result := res;
end;

procedure TDirectoryModel.QuickSort(L, R: Int32);
var
  i, j: Int32;
  pivot, temp: TFileItem;
begin
  if L >= R then Exit;

  i := L;
  j := R;
  pivot := FItems[(L + R) div 2];

  repeat
    while CompareItems(FItems[i], pivot) < 0 do
      Inc(i);
    while CompareItems(FItems[j], pivot) > 0 do
      Dec(j);

    if i <= j then
    begin
      temp := FItems[i];
      FItems[i] := FItems[j];
      FItems[j] := temp;
      Inc(i);
      Dec(j);
    end;
  until i > j;

  if L < j then QuickSort(L, j);
  if i < R then QuickSort(i, R);
end;

procedure TDirectoryModel.Sort(AColumn: Int32; AAscending: Boolean);
begin
  FSortColumn := AColumn;
  FSortAscending := AAscending;
  if FItems.Count > 1 then
    QuickSort(0, FItems.Count - 1);
end;

end.
