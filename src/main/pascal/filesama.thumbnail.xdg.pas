// filesama.thumbnail.xdg.pas — FreeDesktop XDG thumbnail cache specification compliance
// Copyright (c) 2026 Dio Affriza — SPDX-License-Identifier: MPL-2.0

unit FileSama.Thumbnail.Xdg;

interface

uses
  Classes, SysUtils, Streams, Security.Crypto, Floria.DynLib,
  Floria.Blend,
  Floria.Image.Core,
  Floria.Hash.CRC,
  Floria.Hash.Adler,
  Floria.Compression.Deflate,
  Floria.Compression.Zlib;

type
  TThumbnailSize = (tsNormal, tsLarge);

function  ThumbnailSizeToPixels(ASize: TThumbnailSize): Int32;
function  PixelsToThumbnailSize(APixels: Int32): TThumbnailSize;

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

const
  PNG_SIG: array[0..7] of Byte = ($89, $50, $4E, $47, $0D, $0A, $1A, $0A);

function c_getpid(): cint; external 'c' name 'getpid';

function ThumbnailSizeToPixels(ASize: TThumbnailSize): Int32;
begin
  case ASize of
    tsNormal: Result := 128;
    tsLarge:  Result := 256;
  end;
end;

function PixelsToThumbnailSize(APixels: Int32): TThumbnailSize;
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
  i: Int32;
  b: Byte;
begin
  canonical := ExpandFileName(AFilePath);
  Result := 'file://';
  for i := 0 to Length(canonical) - 1 do
  begin
    b := Byte(canonical[i]);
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

function CalculateUriMd5(const AUri: string): string;
begin
  Result := Md5Hex(AUri);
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

function ChunkTypeEquals(const ATag: array of Byte; const S: string): Boolean;
begin
  Result := (Length(S) = 4) and
            (ATag[0] = Byte(S[0])) and (ATag[1] = Byte(S[1])) and
            (ATag[2] = Byte(S[2])) and (ATag[3] = Byte(S[3]));
end;

function BytesToAsciiString(const ABuf: TBytes; AStart, ACount: Int32): string;
var
  i: Int32;
begin
  Result := '';
  for i := 0 to ACount - 1 do
    Result := Result + Chr(ABuf[AStart + i]);
end;

function ReadPngThumbnailMTime(const APngPath: string): Int64;
var
  FS: TFileInputStream;
  sig: array[0..7] of Byte;
  chunkLenBE, chunkLen: UInt32;
  chunkType: array[0..3] of Byte;
  dataBuf: TBytes;
  nullPos, i: Int32;
  keyStr, valStr: string;
  crcBytes: array[0..3] of Byte;
  totalSize: Int64;
begin
  Result := -1;
  if not FileExists(APngPath) then Exit;

  try
    FS := TFileInputStream.Create(APngPath);
    try
      totalSize := FloriaStreamGetSize(FS);
      if totalSize < 33 then Exit;
      if not FloriaStreamReadExact(FS, @sig[0], 8) then Exit;
      if not FloriaCompareMem(@sig[0], @PNG_SIG[0], 8) then Exit;

      while FloriaStreamGetPos(FS) < totalSize do
      begin
        if not FloriaStreamReadExact(FS, @chunkLenBE, 4) then Break;
        chunkLen := BEtoN(chunkLenBE);
        if not FloriaStreamReadExact(FS, @chunkType[0], 4) then Break;

        if ChunkTypeEquals(chunkType, 'tEXt') then
        begin
          if (chunkLen > 0) and (chunkLen < 65536) then
          begin
            SetLength(dataBuf, Int32(chunkLen));
            if FloriaStreamReadExact(FS, @dataBuf[0], Int32(chunkLen)) then
            begin
              nullPos := -1;
              for i := 0 to Int32(chunkLen) - 1 do
              begin
                if dataBuf[i] = 0 then
                begin
                  nullPos := i;
                  Break;
                end;
              end;
              if nullPos > 0 then
              begin
                keyStr := BytesToAsciiString(dataBuf, 0, nullPos);
                valStr := BytesToAsciiString(dataBuf, nullPos + 1, Int32(chunkLen) - nullPos - 1);
                if keyStr = 'Thumb::MTime' then
                begin
                  Result := StrToInt64Def(valStr, -1);
                  Exit;
                end;
              end;
            end;
          end
          else
            FloriaStreamSeekRel(FS, Int64(chunkLen));

          FloriaStreamReadExact(FS, @crcBytes[0], 4);
        end
        else if ChunkTypeEquals(chunkType, 'IEND') then
          Break
        else
          FloriaStreamSeekRel(FS, Int64(chunkLen) + 4);
      end;
    finally
      FS.Close();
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

procedure WriteChunk(AStream: TOutputStream; const AType: string; const AData: Pointer; const ALength: UInt32);
var
  LenBE, CRCVal: UInt32;
  TypeBytes: array[0..3] of Byte;
begin
  LenBE := NtoBE(ALength);
  FloriaStreamWriteBuffer(AStream, @LenBE, 4);

  TypeBytes[0] := Byte(AType[0]);
  TypeBytes[1] := Byte(AType[1]);
  TypeBytes[2] := Byte(AType[2]);
  TypeBytes[3] := Byte(AType[3]);
  FloriaStreamWriteBuffer(AStream, @TypeBytes[0], 4);

  CRCVal := UpdateCRC32(0, @TypeBytes[0], 4);
  if ALength > 0 then
  begin
    FloriaStreamWriteBuffer(AStream, AData, Int32(ALength));
    CRCVal := UpdateCRC32(CRCVal, AData, ALength);
  end;

  CRCVal := NtoBE(CRCVal);
  FloriaStreamWriteBuffer(AStream, @CRCVal, 4);
end;

procedure WriteTextChunk(AStream: TOutputStream; const AKey, AValue: string);
var
  buf: TBytes;
  kLen, vLen, i: Int32;
begin
  kLen := Length(AKey);
  vLen := Length(AValue);
  SetLength(buf, kLen + 1 + vLen);
  for i := 0 to kLen - 1 do
    buf[i] := Byte(AKey[i]);
  buf[kLen] := 0;
  for i := 0 to vLen - 1 do
    buf[kLen + 1 + i] := Byte(AValue[i]);
  WriteChunk(AStream, 'tEXt', @buf[0], UInt32(Length(buf)));
end;

procedure SaveThumbnailPng(const ATargetPath: string; AImage: TFloriaImage;
                           const ASourceUri: string; ASourceMTime: Int64);
type
  PUInt32 = ^UInt32;
var
  FS: TFileOutputStream;
  tmpPath: string;
  targetDir: string;
  W, H: Int32;
  IHDRData: array[0..12] of Byte;
  RawScanlines: TMemoryOutputStream;
  FilterByte: Byte;
  Y, X: Int32;
  row: PBgraPixel;
  PixelRGBA: array[0..3] of Byte;
  IDATData: TBytes;
begin
  if (AImage = nil) or (AImage.Width <= 0) or (AImage.Height <= 0) then Exit;

  targetDir := ExtractFileDir(ATargetPath);
  if not DirectoryExists(targetDir) then
    ForceDirectories(targetDir);

  tmpPath := ATargetPath + '.tmp.' + IntToStr(c_getpid());
  FS := TFileOutputStream.Create(tmpPath, fmCreate);
  try
    W := AImage.Width;
    H := AImage.Height;

    // 1. Write PNG Signature
    FloriaStreamWriteBuffer(FS, @PNG_SIG[0], 8);

    // 2. Write IHDR Chunk
    PUInt32(@IHDRData[0])^ := NtoBE(UInt32(W));
    PUInt32(@IHDRData[4])^ := NtoBE(UInt32(H));
    IHDRData[8] := 8;  // 8-bit depth
    IHDRData[9] := 6;  // ColorType 6 (RGBA)
    IHDRData[10] := 0; // Compression (Deflate)
    IHDRData[11] := 0; // Filter method
    IHDRData[12] := 0; // Interlace (None)
    WriteChunk(FS, 'IHDR', @IHDRData[0], 13);

    // 3. Write XDG Thumb Metadata Text Chunks
    WriteTextChunk(FS, 'Thumb::URI', ASourceUri);
    WriteTextChunk(FS, 'Thumb::MTime', IntToStr(ASourceMTime));
    WriteTextChunk(FS, 'Software', 'Filesama');

    // 4. Compress Scanlines into IDAT Chunk
    RawScanlines := TMemoryOutputStream.Create();
    try
      FilterByte := 0; // None
      for Y := 0 to H - 1 do
      begin
        RawScanlines.Write(@FilterByte, 1);
        row := PBgraPixel(AImage.Scanline[Y]);
        for X := 0 to W - 1 do
        begin
          PixelRGBA[0] := row^.R;
          PixelRGBA[1] := row^.G;
          PixelRGBA[2] := row^.B;
          PixelRGBA[3] := row^.A;
          RawScanlines.Write(@PixelRGBA[0], 4);
          Inc(row);
        end;
      end;

      IDATData := ZlibCompress(RawScanlines.FBuf, RawScanlines.FSize, fclDefault);
      if Length(IDATData) > 0 then
        WriteChunk(FS, 'IDAT', @IDATData[0], UInt32(Length(IDATData)));
    finally
      RawScanlines.Free();
    end;

    // 5. Write IEND Chunk
    WriteChunk(FS, 'IEND', nil, 0);
  finally
    FS.Close();
  end;

  // Atomically rename tmp file to destination target
  if FileExists(ATargetPath) then
    DeleteFile(ATargetPath);
  RenameFile(tmpPath, ATargetPath);
end;

end.
