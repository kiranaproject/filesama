// filesama.thumbnail.generator.pas — thumbnail generation engine (Native & CLI fallback)
// Copyright (c) 2026 Dio Affriza — SPDX-License-Identifier: MPL-2.0

unit FileSama.Thumbnail.Generator;

interface

uses
  SysUtils, Classes, Math, IO.Files, IO.Process,
  Floria.DynLib, Floria.Toolkit.Types,
  Floria.Image.Core,
  Floria.Image.PNG,
  Floria.Image.JPEG,
  Floria.Image.BMP,
  Floria.Image.GIF,
  Floria.Image.WebP,
  Floria.Canvas.CPU,
  Floria.SVG.Rasterizer,
  FileSama.Thumbnail.Xdg;

type
  TThumbnailBadge = (tbNone, tbVideo, tbPdf);

  TThumbnailGenerator = class
  public
    static function  CanGenerate(const AFilePath: string): Boolean;
    static function  GetFileCategory(const AFilePath: string; out ABadge: TThumbnailBadge): Boolean;
    static function  RunCommandTimeout(const AExe: string; const AParams: array of string; ATimeoutMs: UInt32): Boolean;
    static function  GenerateRawThumbnail(const AFilePath: string; ATargetSize: Int32; out ABadge: TThumbnailBadge): TFloriaImage;
    static function  FrameThumbnail(ASourceImg: TFloriaImage; ATargetW, ATargetH: Int32; ABadge: TThumbnailBadge; ADarkMode: Boolean): TFloriaImage;
    static function  GetOrGenerateThumbnail(const AFilePath: string; ASourceMTime: Int64; ATargetPixels: Int32; ADarkMode: Boolean; out ABadge: TThumbnailBadge): TFloriaImage;
  end;

implementation

const
  MAX_NATIVE_IMAGE_BYTES = 50 * 1024 * 1024; // 50 MB
  CLI_TIMEOUT_MS = 5000;                      // 5 seconds

function c_getpid(): cint; external 'c' name 'getpid';

static function TThumbnailGenerator.GetFileCategory(const AFilePath: string; out ABadge: TThumbnailBadge): Boolean;
var
  ext: string;
begin
  Result := True;
  ABadge := tbNone;
  ext := LowerCase(ExtractFileExt(AFilePath));

  // Native raster images
  if (ext = '.png') or (ext = '.jpg') or (ext = '.jpeg') or
     (ext = '.webp') or (ext = '.bmp') or (ext = '.gif') then
    Exit;

  // Vector graphics
  if (ext = '.svg') then
    Exit;

  // Videos (ffmpegthumbnailer)
  if (ext = '.mp4') or (ext = '.mkv') or (ext = '.avi') or
     (ext = '.mov') or (ext = '.webm') or (ext = '.flv') or
     (ext = '.wmv') or (ext = '.m4v') or (ext = '.mpg') or
     (ext = '.mpeg') then
  begin
    ABadge := tbVideo;
    Exit;
  end;

  // PDF (pdftoppm)
  if (ext = '.pdf') then
  begin
    ABadge := tbPdf;
    Exit;
  end;

  Result := False;
end;

static function TThumbnailGenerator.CanGenerate(const AFilePath: string): Boolean;
var
  badge: TThumbnailBadge;
begin
  Result := GetFileCategory(AFilePath, badge);
end;

static function TThumbnailGenerator.RunCommandTimeout(const AExe: string; const AParams: array of string; ATimeoutMs: UInt32): Boolean;
var
  P: TSubprocess;
  i: Int32;
  startTick: UInt64;
  outStr, errStr: string;
begin
  Result := False;
  P := TSubprocess.Create(AExe);
  try
    for i := Low(AParams) to High(AParams) do
      P.Args.Add(AParams[i]);

    try
      P.Start();
    except
      Exit(False);
    end;

    startTick := GetTickCount64();
    while P.Read(20, outStr, errStr) do
    begin
      if (GetTickCount64() - startTick) > UInt64(ATimeoutMs) then
      begin
        try
          P.Terminate();
        except
        end;
        Exit(False);
      end;
    end;

    Result := (P.WaitForExit() = 0);
  finally
    P.Free();
  end;
end;

static function TThumbnailGenerator.GenerateRawThumbnail(const AFilePath: string; ATargetSize: Int32; out ABadge: TThumbnailBadge): TFloriaImage;
var
  ext: string;
  fSize: Int64;
  loadedImg, scaledImg: TFloriaImage;
  origW, origH: Int32;
  drawW, drawH: Int32;
  scaleFactor: Float64;
  tmpOut: string;
  pdfPrefix: string;
begin
  Result := nil;
  ABadge := tbNone;
  if not GetFileCategory(AFilePath, ABadge) then Exit;

  ext := LowerCase(ExtractFileExt(AFilePath));

  // Verify regular file and size limit
  fSize := FileSize(AFilePath);
  if fSize < 0 then Exit;

  // 1. Native Raster Images
  if (ext = '.png') or (ext = '.jpg') or (ext = '.jpeg') or
     (ext = '.webp') or (ext = '.bmp') or (ext = '.gif') then
  begin
    if fSize > MAX_NATIVE_IMAGE_BYTES then Exit;

    try
      loadedImg := TFloriaImage.CreateFromFile(AFilePath);
    except
      Exit(nil);
    end;

    if (loadedImg = nil) or (loadedImg.Width <= 0) or (loadedImg.Height <= 0) then
    begin
      if loadedImg <> nil then loadedImg.Free();
      Exit(nil);
    end;

    origW := loadedImg.Width;
    origH := loadedImg.Height;
    scaleFactor := Min(Float64(ATargetSize) / origW, Float64(ATargetSize) / origH);
    if scaleFactor >= 1.0 then
    begin
      // Image is smaller than target box, keep as-is
      Exit(loadedImg);
    end;

    drawW := Max(1, Round(origW * scaleFactor));
    drawH := Max(1, Round(origH * scaleFactor));
    try
      scaledImg := loadedImg.CreateScaled(drawW, drawH, True);
      Result := scaledImg;
    finally
      loadedImg.Free();
    end;
    Exit;
  end;

  // 2. Vector SVG
  if (ext = '.svg') then
  begin
    try
      Result := TFloriaSVGRenderer.RenderFileToImage(AFilePath, ATargetSize, ATargetSize);
    except
      Result := nil;
    end;
    Exit;
  end;

  // 3. Video via ffmpegthumbnailer
  if (ABadge = tbVideo) then
  begin
    tmpOut := Format('/tmp/fs_thumb_vid_%d_%d.png', [c_getpid(), Random(1000000)]);
    try
      if RunCommandTimeout('/usr/bin/ffmpegthumbnailer',
        ['-i', AFilePath, '-o', tmpOut, '-s', IntToStr(ATargetSize), '-t', '10%', '-q', '8'],
        CLI_TIMEOUT_MS) and FileExists(tmpOut) then
      begin
        try
          Result := TFloriaImage.CreateFromFile(tmpOut);
        except
          Result := nil;
        end;
      end;
    finally
      if FileExists(tmpOut) then
        DeleteFile(tmpOut);
    end;
    Exit;
  end;

  // 4. PDF via pdftoppm
  if (ABadge = tbPdf) then
  begin
    pdfPrefix := Format('/tmp/fs_thumb_pdf_%d_%d', [c_getpid(), Random(1000000)]);
    tmpOut := pdfPrefix + '.png';
    try
      if RunCommandTimeout('/usr/bin/pdftoppm',
        ['-png', '-singlefile', '-scale-to', IntToStr(ATargetSize), AFilePath, pdfPrefix],
        CLI_TIMEOUT_MS) and FileExists(tmpOut) then
      begin
        try
          Result := TFloriaImage.CreateFromFile(tmpOut);
        except
          Result := nil;
        end;
      end;
    finally
      if FileExists(tmpOut) then
        DeleteFile(tmpOut);
    end;
    Exit;
  end;
end;

static function TThumbnailGenerator.FrameThumbnail(ASourceImg: TFloriaImage; ATargetW, ATargetH: Int32; ABadge: TThumbnailBadge; ADarkMode: Boolean): TFloriaImage;
var
  framed: TFloriaImage;
  canvas: TFloriaCanvasCPU;
  maxContentW, maxContentH: Int32;
  origW, origH: Int32;
  drawW, drawH: Int32;
  drawX, drawY: Float64;
  scaleFactor: Float64;
  borderR, borderG, borderB, borderA: Float64;
  badgeX, badgeY: Float64;
begin
  if (ASourceImg = nil) or (ASourceImg.Width <= 0) or (ASourceImg.Height <= 0) then Exit(nil);

  framed := TFloriaImage.Create(ATargetW, ATargetH, fpfBGRA32);
  framed.Clear(0, 0, 0, 0);

  canvas := TFloriaCanvasCPU.Create(framed);
  try
    maxContentW := Max(1, ATargetW - 4);
    maxContentH := Max(1, ATargetH - 4);

    origW := ASourceImg.Width;
    origH := ASourceImg.Height;
    scaleFactor := Min(Float64(maxContentW) / origW, Float64(maxContentH) / origH);

    drawW := Max(1, Round(origW * scaleFactor));
    drawH := Max(1, Round(origH * scaleFactor));
    drawX := (ATargetW - drawW) / 2.0;
    drawY := (ATargetH - drawH) / 2.0;

    // 1. Clip to rounded image content and draw scaled image
    canvas.PushClipRoundedRect(drawX, drawY, drawW, drawH, 2.0);
    canvas.DrawImageScaled(drawX, drawY, drawW, drawH, ASourceImg, 1.0);
    canvas.PopClipRoundedRect();

    // 2. Subtle 1px frame border
    if ADarkMode then
    begin
      borderR := 1.0; borderG := 1.0; borderB := 1.0; borderA := 0.20;
    end
    else
    begin
      borderR := 0.0; borderG := 0.0; borderB := 0.0; borderA := 0.18;
    end;
    canvas.DrawRoundedRectOutline(drawX, drawY, drawW, drawH, 2.0, 1.0, borderR, borderG, borderB, borderA);

    // 3. Badges for video / PDF
    if (ABadge = tbVideo) and (drawW >= 24) and (drawH >= 24) then
    begin
      badgeX := drawX + drawW - 14.0;
      badgeY := drawY + drawH - 12.0;
      // Purple background pill
      canvas.DrawRoundedRect(badgeX, badgeY, 14.0, 11.0, 2.0, 0.54, 0.36, 0.96, 0.95);
      // White play triangle inside pill
      canvas.DrawRect(Round(badgeX + 3), Round(badgeY + 2), 2, 7, 1.0, 1.0, 1.0, 0.95);
      canvas.DrawRect(Round(badgeX + 6), Round(badgeY + 3), 2, 5, 1.0, 1.0, 1.0, 0.95);
      canvas.DrawRect(Round(badgeX + 9), Round(badgeY + 4), 2, 3, 1.0, 1.0, 1.0, 0.95);
    end
    else if (ABadge = tbPdf) and (drawW >= 24) and (drawH >= 24) then
    begin
      badgeX := drawX + drawW - 14.0;
      badgeY := drawY + drawH - 12.0;
      // Crimson background pill
      canvas.DrawRoundedRect(badgeX, badgeY, 14.0, 11.0, 2.0, 0.93, 0.27, 0.27, 0.95);
      // White badge indicator
      canvas.DrawRect(Round(badgeX + 3), Round(badgeY + 3), 8, 2, 1.0, 1.0, 1.0, 0.95);
      canvas.DrawRect(Round(badgeX + 3), Round(badgeY + 6), 5, 2, 1.0, 1.0, 1.0, 0.95);
    end;
  finally
    canvas.Free();
  end;

  Result := framed;
end;

static function TThumbnailGenerator.GetOrGenerateThumbnail(const AFilePath: string; ASourceMTime: Int64; ATargetPixels: Int32; ADarkMode: Boolean; out ABadge: TThumbnailBadge): TFloriaImage;
var
  thumbSize: TThumbnailSize;
  thumbPath: string;
  rawImg: TFloriaImage;
  uriStr: string;
begin
  Result := nil;
  ABadge := tbNone;

  if not CanGenerate(AFilePath) then Exit;

  // Check if previously recorded as failed for this mtime
  if IsThumbnailFailValid(AFilePath, ASourceMTime) then Exit;

  thumbSize := PixelsToThumbnailSize(ATargetPixels);
  thumbPath := GetThumbnailPath(AFilePath, thumbSize);

  // 1. Try reading from existing valid XDG cache
  if IsThumbnailValid(thumbPath, ASourceMTime) then
  begin
    GetFileCategory(AFilePath, ABadge);
    try
      rawImg := TFloriaImage.CreateFromFile(thumbPath);
      if rawImg <> nil then
      begin
        Result := FrameThumbnail(rawImg, ATargetPixels, ATargetPixels, ABadge, ADarkMode);
        rawImg.Free();
        Exit;
      end;
    except
      rawImg := nil;
    end;
  end;

  // 2. Generate raw thumbnail
  rawImg := GenerateRawThumbnail(AFilePath, ThumbnailSizeToPixels(thumbSize), ABadge);
  if rawImg = nil then
  begin
    // Record failure in fail directory to avoid repeated attempts
    RecordThumbnailFailure(AFilePath, ASourceMTime);
    Exit(nil);
  end;

  // 3. Save unpadded aspect-fit image into XDG disk cache with PNG metadata
  try
    uriStr := CanonicalizeUri(AFilePath);
    SaveThumbnailPng(thumbPath, rawImg, uriStr, ASourceMTime);
    ClearThumbnailFailure(AFilePath);
  except
  end;

  // 4. Return framed thumbnail for display
  try
    Result := FrameThumbnail(rawImg, ATargetPixels, ATargetPixels, ABadge, ADarkMode);
  finally
    rawImg.Free();
  end;
end;

end.
