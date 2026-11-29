// filesama.model.pas — filesystem directory model and item abstraction
// Copyright (c) 2026 Dio Affriza — SPDX-License-Identifier: MPL-2.0

unit FileSama.Model;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, DateUtils, BaseUnix;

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
    FItems: TFPList;
    FShowHidden: Boolean;
    FSortColumn: Integer;
    FSortAscending: Boolean;

    function  GetCount(): Integer;
    function  GetItem(AIndex: Integer): TFileItem;
    procedure QuickSort(L, R: Integer);
    function  CompareItems(A, B: TFileItem): Integer;
    function  FormatPermissions(AMode: mode_t): string;
  public
    constructor Create();
    destructor Destroy(); override;

    procedure Clear();
    procedure ScanDirectory(const APath: string);
    procedure SearchRecursive(const ARootPath, AQuery: string; AMaxDepth: Integer = 5);
    procedure Sort(AColumn: Integer; AAscending: Boolean);

    function FormatFileSize(Bytes: Int64): string;
    function DetectMimeType(const AFileName: string; AIsDir: Boolean): string;
    function GetTypeDescription(const AFileName: string; AIsDir: Boolean): string;
    function GetIconName(const AFileName: string; AIsDir: Boolean): string;

    property CurrentPath: string read FCurrentPath write FCurrentPath;
    property Count: Integer read GetCount;
    property Items[AIndex: Integer]: TFileItem read GetItem; default;
    property ShowHidden: Boolean read FShowHidden write FShowHidden;
    property SortColumn: Integer read FSortColumn write FSortColumn;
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
  FItems := TFPList.Create();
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
var
  i: Integer;
begin
  for i := 0 to FItems.Count - 1 do
    TFileItem(FItems[i]).Free();
  FItems.Clear();
end;

function TDirectoryModel.GetCount(): Integer;
begin
  Result := FItems.Count;
end;

function TDirectoryModel.GetItem(AIndex: Integer): TFileItem;
begin
  if (AIndex >= 0) and (AIndex < FItems.Count) then
    Result := TFileItem(FItems[AIndex])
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

function TDirectoryModel.FormatPermissions(AMode: mode_t): string;
var
  res: string;
begin
  res := '---------';
  // User
  if (AMode and S_IRUSR) <> 0 then res[1] := 'r';
  if (AMode and S_IWUSR) <> 0 then res[2] := 'w';
  if (AMode and S_IXUSR) <> 0 then res[3] := 'x';
  // Group
  if (AMode and S_IRGRP) <> 0 then res[4] := 'r';
  if (AMode and S_IWGRP) <> 0 then res[5] := 'w';
  if (AMode and S_IXGRP) <> 0 then res[6] := 'x';
  // Other
  if (AMode and S_IROTH) <> 0 then res[7] := 'r';
  if (AMode and S_IWOTH) <> 0 then res[8] := 'w';
  if (AMode and S_IXOTH) <> 0 then res[9] := 'x';
  Result := res;
end;

function GetFileItemIconName(const AFileName: string; AIsDir: Boolean): string;
var
  ext: string;
begin
  if AIsDir then Exit('folder');

  ext := LowerCase(ExtractFileExt(AFileName));
  if (ext <> '') and (ext[1] = '.') then
    Delete(ext, 1, 1);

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

procedure TDirectoryModel.ScanDirectory(const APath: string);
var
  resolved, pattern, full: string;
  sr: TSearchRec;
  st: stat;
  item: TFileItem;
begin
  Clear();

  resolved := ExpandFileName(APath);
  if not DirectoryExists(resolved) then Exit;

  FCurrentPath := resolved;

  pattern := resolved;
  if (Length(pattern) > 0) and (pattern[Length(pattern)] <> '/') then
    pattern := pattern + '/';
  pattern := pattern + '*';

  if FindFirst(pattern, faAnyFile or faHidden, sr) = 0 then
  begin
    try
      repeat
        if (sr.Name <> '.') and (sr.Name <> '..') then
        begin
          if FShowHidden or (Length(sr.Name) = 0) or (sr.Name[1] <> '.') then
          begin
            full := resolved;
            if (Length(full) > 0) and (full[Length(full)] <> '/') then
              full := full + '/';
            full := full + sr.Name;

            item := TFileItem.Create();
            item.Name := sr.Name;
            item.FullPath := full;
            item.IsDirectory := (sr.Attr and faDirectory) <> 0;
            item.IsHidden := (Length(sr.Name) > 0) and (sr.Name[1] = '.');
            item.Size := sr.Size;

            if fpLstat(PChar(full), st) = 0 then
            begin
              item.IsDirectory := fpS_ISDIR(st.st_mode);
              item.IsSymlink := fpS_ISLNK(st.st_mode);
              item.Size := st.st_size;
              item.Permissions := FormatPermissions(st.st_mode);
              item.ModTime := UnixToDateTime(st.st_mtime);
              item.MTime := st.st_mtime;
            end
            else
            begin
              item.IsSymlink := (sr.Attr and faSymLink) <> 0;
              item.Permissions := 'rw-r--r--';
              item.ModTime := FileDateToDateTime(sr.Time);
              item.MTime := sr.Time;
            end;

            item.ModTimeFormatted := FormatDateTime('yyyy-mm-dd hh:nn', item.ModTime);
            item.MimeType := DetectMimeType(sr.Name, item.IsDirectory);
            item.TypeDescription := GetTypeDescription(sr.Name, item.IsDirectory);
            item.IconName := GetFileItemIconName(sr.Name, item.IsDirectory);

            if item.IsDirectory then
              item.SizeFormatted := '--'
            else
              item.SizeFormatted := FormatFileSize(item.Size);

            FItems.Add(item);
          end;
        end;
      until FindNext(sr) <> 0;
    finally
      FindClose(sr);
    end;
  end;

  Sort(FSortColumn, FSortAscending);
end;

procedure TDirectoryModel.SearchRecursive(const ARootPath, AQuery: string; AMaxDepth: Integer);
var
  resolved, queryLower: string;

  procedure Recurse(const ADir: string; CurrentDepth: Integer);
  var
    sr: TSearchRec;
    st: stat;
    full, relName: string;
    item: TFileItem;
    matches: Boolean;
  begin
    if CurrentDepth > AMaxDepth then Exit;
    if FindFirst(IncludeTrailingPathDelimiter(ADir) + '*', faAnyFile or faHidden, sr) = 0 then
    begin
      try
        repeat
          if (sr.Name = '.') or (sr.Name = '..') then Continue;
          if not FShowHidden and (Length(sr.Name) > 0) and (sr.Name[1] = '.') then Continue;

          full := IncludeTrailingPathDelimiter(ADir) + sr.Name;
          matches := (queryLower = '') or (Pos(queryLower, LowerCase(sr.Name)) > 0);

          if matches then
          begin
            item := TFileItem.Create();
            relName := Copy(full, Length(resolved) + 1, MaxInt);
            if (Length(relName) > 0) and (relName[1] = '/') then
              relName := Copy(relName, 2, MaxInt);
            item.Name := relName;
            item.FullPath := full;
            item.IsDirectory := (sr.Attr and faDirectory) <> 0;
            item.IsHidden := (Length(sr.Name) > 0) and (sr.Name[1] = '.');
            item.Size := sr.Size;

            if fpLstat(PChar(full), st) = 0 then
            begin
              item.IsDirectory := fpS_ISDIR(st.st_mode);
              item.IsSymlink := fpS_ISLNK(st.st_mode);
              item.Size := st.st_size;
              item.Permissions := FormatPermissions(st.st_mode);
              item.ModTime := UnixToDateTime(st.st_mtime);
              item.MTime := st.st_mtime;
            end
            else
            begin
              item.IsSymlink := (sr.Attr and faSymLink) <> 0;
              item.Permissions := 'rw-r--r--';
              item.ModTime := FileDateToDateTime(sr.Time);
              item.MTime := sr.Time;
            end;

            item.ModTimeFormatted := FormatDateTime('yyyy-mm-dd hh:nn', item.ModTime);
            item.MimeType := DetectMimeType(sr.Name, item.IsDirectory);
            item.TypeDescription := GetTypeDescription(sr.Name, item.IsDirectory);
            item.IconName := GetFileItemIconName(sr.Name, item.IsDirectory);

            if item.IsDirectory then
              item.SizeFormatted := '--'
            else
              item.SizeFormatted := FormatFileSize(item.Size);

            FItems.Add(item);
          end;

          if ((sr.Attr and faDirectory) <> 0) and ((sr.Attr and faSymLink) = 0) then
            Recurse(full, CurrentDepth + 1);

        until FindNext(sr) <> 0;
      finally
        FindClose(sr);
      end;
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

function TDirectoryModel.CompareItems(A, B: TFileItem): Integer;
var
  res: Integer;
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
        if A.ModTime < B.ModTime then res := -1
        else if A.ModTime > B.ModTime then res := 1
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

procedure TDirectoryModel.QuickSort(L, R: Integer);
var
  i, j: Integer;
  pivot, temp: TFileItem;
begin
  if L >= R then Exit;

  i := L;
  j := R;
  pivot := TFileItem(FItems[(L + R) div 2]);

  repeat
    while CompareItems(TFileItem(FItems[i]), pivot) < 0 do
      Inc(i);
    while CompareItems(TFileItem(FItems[j]), pivot) > 0 do
      Dec(j);

    if i <= j then
    begin
      temp := TFileItem(FItems[i]);
      FItems[i] := FItems[j];
      FItems[j] := temp;
      Inc(i);
      Dec(j);
    end;
  until i > j;

  if L < j then QuickSort(L, j);
  if i < R then QuickSort(i, R);
end;

procedure TDirectoryModel.Sort(AColumn: Integer; AAscending: Boolean);
begin
  FSortColumn := AColumn;
  FSortAscending := AAscending;
  if FItems.Count > 1 then
    QuickSort(0, FItems.Count - 1);
end;

end.
