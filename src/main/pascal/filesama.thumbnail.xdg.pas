// filesama.thumbnail.xdg.pas — FreeDesktop XDG thumbnail cache specification compliance
// Copyright (c) 2026 Dio Affriza — SPDX-License-Identifier: MPL-2.0

unit FileSama.Thumbnail.Xdg;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, md5, BaseUnix,
  Floria.Image.Core,
  Floria.Hash.CRC,
  Floria.Hash.Adler,
  Floria.Compression.Deflate,
  Floria.Compression.Zlib;

type
  TThumbnailSize = (tsNormal, tsLarge);

const
  PNG_SIGNATURE: array[0..7] of Byte = ($89, $50, $4E, $47, $0D, $0A, $1A, $0A);

function  ThumbnailSizeToPixels(ASize: TThumbnailSize): Integer;
function  PixelsToThumbnailSize(APixels: Integer): TThumbnailSize;

function  GetXdgCacheHome(): string;
function  GetThumbnailCacheDir(ASize: TThumbnailSize): string;
function  GetThumbnailFailDir(): string;

function  CanonicalizeUri(const AFilePath: string): string;
function  CalculateUriMd5(const AUri: string): string;

function  GetThumbnailPath(const AFilePath: string; ASize: TThumbnailSize): string;
function  GetThumbnailFailPath(const AFilePath: string): string;

function  ReadPngThumbnailMTime(const APngPath: string): Int64;
function  IsThumbnailValid(const AThumbnailPath: string; ASourceMTime: Int64): Boolean;
function  IsThumbnailFailValid(const AFilePath: string; ASourceMTime: Int64): Boolean;

procedure RecordThumbnailFailure(const AFilePath: string; ASourceMTime: Int64);
procedure ClearThumbnailFailure(const AFilePath: string);

procedure SaveThumbnailPng(const ATargetPath: string; AImage: TFloriaImage;
                           const ASourceUri: string; ASourceMTime: Int64);

implementation

function ThumbnailSizeToPixels(ASize: TThumbnailSize): Integer;
begin
  case ASize of
    tsNormal: Result := 128;
    tsLarge:  Result := 256;
  end;
end;

function PixelsToThumbnailSize(APixels: Integer): TThumbnailSize;
begin
  if APixels <= 128 then
    Result := tsNormal
  else
    Result := tsLarge;
end;

function GetXdgCacheHome(): string;
begin
  Result := GetEnvironmentVariable('XDG_CACHE_HOME');
  if Result = '' then
    Result := GetEnvironmentVariable('HOME') + '/.cache';
end;

function GetThumbnailCacheDir(ASize: TThumbnailSize): string;
begin
  case ASize of
    tsNormal: Result := GetXdgCacheHome() + '/thumbnails/normal';
    tsLarge:  Result := GetXdgCacheHome() + '/thumbnails/large';
  end;
end;

function GetThumbnailFailDir(): string;
begin
  Result := GetXdgCacheHome() + '/thumbnails/fail/filesama';
end;

function CanonicalizeUri(const AFilePath: string): string;
var
  canonical: string;
  i: Integer;
  c: Char;
begin
  canonical := ExpandFileName(AFilePath);
  Result := 'file://';
  for i := 1 to Length(canonical) do
  begin
    c := canonical[i];
    if c in ['A'..'Z', 'a'..'z', '0'..'9', '-', '_', '.', '~', '/'] then
      Result := Result + c
    else
      Result := Result + '%' + IntToHex(Ord(c), 2);
  end;
end;

function CalculateUriMd5(const AUri: string): string;
begin
  Result := LowerCase(MD5Print(MD5String(AUri)));
end;

function GetThumbnailPath(const AFilePath: string; ASize: TThumbnailSize): string;
var
  uri, hashStr: string;
begin
  uri := CanonicalizeUri(AFilePath);
  hashStr := CalculateUriMd5(uri);
  Result := GetThumbnailCacheDir(ASize) + '/' + hashStr + '.png';
end;

function GetThumbnailFailPath(const AFilePath: string): string;
var
  uri, hashStr: string;
begin
  uri := CanonicalizeUri(AFilePath);
  hashStr := CalculateUriMd5(uri);
  Result := GetThumbnailFailDir() + '/' + hashStr + '.png';
end;

function ReadPngThumbnailMTime(const APngPath: string): Int64;
var
  FS: TFileStream;
  sig: array[0..7] of Byte;
  chunkLenBE, chunkLen: Cardinal;
  chunkType: array[0..3] of AnsiChar;
  chunkTypeStr: AnsiString;
  dataBuf: AnsiString;
  nullPos: Integer;
  keyStr, valStr: AnsiString;
  crcBytes: array[0..3] of Byte;
begin
  Result := -1;
  if not FileExists(APngPath) then Exit;

  try
    FS := TFileStream.Create(APngPath, fmOpenRead or fmShareDenyNone);
    try
      if FS.Size < 33 then Exit;
      if FS.Read(sig[0], 8) <> 8 then Exit;
      if not CompareMem(@sig[0], @PNG_SIGNATURE[0], 8) then Exit;

      while FS.Position < FS.Size do
      begin
        if FS.Read(chunkLenBE, 4) <> 4 then Break;
        chunkLen := BEtoN(chunkLenBE);
        if FS.Read(chunkType[0], 4) <> 4 then Break;
        SetString(chunkTypeStr, PAnsiChar(@chunkType[0]), 4);

        if chunkTypeStr = 'tEXt' then
        begin
          if (chunkLen > 0) and (chunkLen < 65536) then
          begin
            SetLength(dataBuf, chunkLen);
            if FS.Read(dataBuf[1], chunkLen) = Integer(chunkLen) then
            begin
              nullPos := Pos(#0, dataBuf);
              if nullPos > 1 then
              begin
                keyStr := Copy(dataBuf, 1, nullPos - 1);
                valStr := Copy(dataBuf, nullPos + 1, MaxInt);
                if keyStr = 'Thumb::MTime' then
                begin
                  Result := StrToInt64Def(string(valStr), -1);
                  Exit;
                end;
              end;
            end;
          end
          else
            FS.Seek(chunkLen, soCurrent);

          FS.Read(crcBytes[0], 4);
        end
        else if (chunkTypeStr = 'IEND') then
          Break
        else
        begin
          // Skip chunk data and CRC
          FS.Seek(chunkLen + 4, soCurrent);
        end;
      end;
    finally
      FS.Free();
    end;
  except
    Result := -1;
  end;
end;

function IsThumbnailValid(const AThumbnailPath: string; ASourceMTime: Int64): Boolean;
var
  cachedMTime: Int64;
begin
  if not FileExists(AThumbnailPath) then Exit(False);

  cachedMTime := ReadPngThumbnailMTime(AThumbnailPath);
  if cachedMTime > 0 then
    Exit(cachedMTime = ASourceMTime);

  // Fallback if no Thumb::MTime metadata exists
  Result := (FileAge(AThumbnailPath) >= ASourceMTime);
end;

function IsThumbnailFailValid(const AFilePath: string; ASourceMTime: Int64): Boolean;
var
  failPath: string;
  cachedMTime: Int64;
begin
  failPath := GetThumbnailFailPath(AFilePath);
  if not FileExists(failPath) then Exit(False);

  cachedMTime := ReadPngThumbnailMTime(failPath);
  if cachedMTime > 0 then
    Exit(cachedMTime = ASourceMTime);

  Result := (FileAge(failPath) >= ASourceMTime);
end;

procedure RecordThumbnailFailure(const AFilePath: string; ASourceMTime: Int64);
var
  failDir, failPath: string;
  dummyImg: TFloriaImage;
begin
  failDir := GetThumbnailFailDir();
  if not DirectoryExists(failDir) then
    ForceDirectories(failDir);

  failPath := GetThumbnailFailPath(AFilePath);
  dummyImg := TFloriaImage.Create(1, 1, fpfBGRA32);
  try
    dummyImg.Clear(0, 0, 0, 0);
    SaveThumbnailPng(failPath, dummyImg, CanonicalizeUri(AFilePath), ASourceMTime);
  finally
    dummyImg.Free();
  end;
end;

procedure ClearThumbnailFailure(const AFilePath: string);
var
  failPath: string;
begin
  failPath := GetThumbnailFailPath(AFilePath);
  if FileExists(failPath) then
    DeleteFile(failPath);
end;

procedure WriteChunk(AStream: TStream; const AType: AnsiString; const AData: Pointer; const ALength: Cardinal);
var
  LenBE, CRCVal: Cardinal;
  TypeBytes: array[0..3] of Byte;
begin
  LenBE := NtoBE(ALength);
  AStream.WriteBuffer(LenBE, 4);

  TypeBytes[0] := Ord(AType[1]);
  TypeBytes[1] := Ord(AType[2]);
  TypeBytes[2] := Ord(AType[3]);
  TypeBytes[3] := Ord(AType[4]);
  AStream.WriteBuffer(TypeBytes[0], 4);

  CRCVal := UpdateCRC32(0, @TypeBytes[0], 4);
  if ALength > 0 then
  begin
    AStream.WriteBuffer(AData^, ALength);
    CRCVal := UpdateCRC32(CRCVal, AData, ALength);
  end;

  CRCVal := NtoBE(CRCVal);
  AStream.WriteBuffer(CRCVal, 4);
end;

procedure WriteTextChunk(AStream: TStream; const AKey, AValue: AnsiString);
var
  payload: AnsiString;
begin
  payload := AKey + #0 + AValue;
  WriteChunk(AStream, 'tEXt', PAnsiChar(payload), Length(payload));
end;

procedure SaveThumbnailPng(const ATargetPath: string; AImage: TFloriaImage;
                           const ASourceUri: string; ASourceMTime: Int64);
var
  FS: TFileStream;
  tmpPath: string;
  targetDir: string;
  W, H: Integer;
  IHDRData: array[0..12] of Byte;
  RawScanlines: TMemoryStream;
  FilterByte: Byte;
  Y, X: Integer;
  row: PBgraPixel;
  PixelRGBA: array[0..3] of Byte;
  IDATData: TBytes;
begin
  if (AImage = nil) or (AImage.Width <= 0) or (AImage.Height <= 0) then Exit;

  targetDir := ExtractFileDir(ATargetPath);
  if not DirectoryExists(targetDir) then
    ForceDirectories(targetDir);

  tmpPath := ATargetPath + '.tmp.' + IntToStr(GetProcessID());
  FS := TFileStream.Create(tmpPath, fmCreate);
  try
    W := AImage.Width;
    H := AImage.Height;

    // 1. Write PNG Signature
    FS.WriteBuffer(PNG_SIGNATURE[0], 8);

    // 2. Write IHDR Chunk
    PInteger(@IHDRData[0])^ := NtoBE(Cardinal(W));
    PInteger(@IHDRData[4])^ := NtoBE(Cardinal(H));
    IHDRData[8] := 8;  // 8-bit depth
    IHDRData[9] := 6;  // ColorType 6 (RGBA)
    IHDRData[10] := 0; // Compression (Deflate)
    IHDRData[11] := 0; // Filter method
    IHDRData[12] := 0; // Interlace (None)
    WriteChunk(FS, 'IHDR', @IHDRData[0], 13);

    // 3. Write XDG Thumb Metadata Text Chunks
    WriteTextChunk(FS, 'Thumb::URI', AnsiString(ASourceUri));
    WriteTextChunk(FS, 'Thumb::MTime', AnsiString(IntToStr(ASourceMTime)));
    WriteTextChunk(FS, 'Software', 'Filesama');

    // 4. Compress Scanlines into IDAT Chunk
    RawScanlines := TMemoryStream.Create();
    try
      FilterByte := 0; // None
      for Y := 0 to H - 1 do
      begin
        RawScanlines.WriteBuffer(FilterByte, 1);
        row := PBgraPixel(AImage.Scanline[Y]);
        for X := 0 to W - 1 do
        begin
          PixelRGBA[0] := row[X].R;
          PixelRGBA[1] := row[X].G;
          PixelRGBA[2] := row[X].B;
          PixelRGBA[3] := row[X].A;
          RawScanlines.WriteBuffer(PixelRGBA[0], 4);
        end;
      end;

      IDATData := ZlibCompress(RawScanlines.Memory, RawScanlines.Size, fclDefault);
      if Length(IDATData) > 0 then
        WriteChunk(FS, 'IDAT', @IDATData[0], Length(IDATData));
    finally
      RawScanlines.Free();
    end;

    // 5. Write IEND Chunk
    WriteChunk(FS, 'IEND', nil, 0);
  finally
    FS.Free();
  end;

  // Atomically rename tmp file to destination target
  if FileExists(ATargetPath) then
    DeleteFile(ATargetPath);
  RenameFile(tmpPath, ATargetPath);
end;

end.