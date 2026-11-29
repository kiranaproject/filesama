// filesama.thumbnail.generator.test.pas — tests for thumbnail generator engine
// Copyright (c) 2026 Dio Affriza — SPDX-License-Identifier: MPL-2.0

unit FileSama.Thumbnail.Generator.Test;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpcunit, testregistry, BaseUnix,
  Floria.Image.Core,
  FileSama.Thumbnail.Xdg,
  FileSama.Thumbnail.Generator;

type
  TThumbnailGeneratorTest = class(TTestCase)
  private
    FTestDir: string;
  protected
    procedure SetUp(); override;
    procedure TearDown(); override;
  published
    procedure TestFileCategoryDetection();
    procedure TestNativeRasterThumbnailGenerationAndFraming();
    procedure TestGetOrGenerateThumbnailAndXdgCacheIntegration();
  end;

implementation

procedure TThumbnailGeneratorTest.SetUp();
begin
  FTestDir := '/tmp/filesama_thumbgen_test_' + IntToStr(GetProcessID());
  CreateDir(FTestDir);
end;

procedure TThumbnailGeneratorTest.TearDown();
begin
  if DirectoryExists(FTestDir) then
  begin
    DeleteFile(FTestDir + '/sample_img.png');
    RemoveDir(FTestDir);
  end;
end;

procedure TThumbnailGeneratorTest.TestFileCategoryDetection();
var
  badge: TThumbnailBadge;
begin
  AssertTrue('JPG is supported', TThumbnailGenerator.GetFileCategory('photo.jpg', badge));
  AssertEquals('JPG has no badge', Integer(tbNone), Integer(badge));

  AssertTrue('PNG is supported', TThumbnailGenerator.GetFileCategory('icon.png', badge));
  AssertEquals('PNG has no badge', Integer(tbNone), Integer(badge));

  AssertTrue('SVG is supported', TThumbnailGenerator.GetFileCategory('drawing.svg', badge));
  AssertEquals('SVG has no badge', Integer(tbNone), Integer(badge));

  AssertTrue('MP4 is supported', TThumbnailGenerator.GetFileCategory('movie.mp4', badge));
  AssertEquals('MP4 has video badge', Integer(tbVideo), Integer(badge));

  AssertTrue('PDF is supported', TThumbnailGenerator.GetFileCategory('report.pdf', badge));
  AssertEquals('PDF has pdf badge', Integer(tbPdf), Integer(badge));

  AssertFalse('PAS code is not thumbnailed', TThumbnailGenerator.CanGenerate('main.pas'));
  AssertFalse('Zip archive is not thumbnailed', TThumbnailGenerator.CanGenerate('archive.zip'));
end;

procedure TThumbnailGeneratorTest.TestNativeRasterThumbnailGenerationAndFraming();
var
  srcPath: string;
  img, rawThumb, framedThumb: TFloriaImage;
  badge: TThumbnailBadge;
begin
  srcPath := FTestDir + '/sample_img.png';

  // Create a 120x60 rectangle test image
  img := TFloriaImage.Create(120, 60, fpfBGRA32);
  try
    img.Clear(255, 100, 50, 255);
    SaveThumbnailPng(srcPath, img, 'file://' + srcPath, 1710000000);
  finally
    img.Free();
  end;

  // Generate raw thumbnail with target size 64
  rawThumb := TThumbnailGenerator.GenerateRawThumbnail(srcPath, 64, badge);
  AssertNotNull('Raw thumbnail not nil', rawThumb);
  try
    // Proportional downscale of 120x60 into max 64 -> 64x32
    AssertEquals('Scaled width', 64, rawThumb.Width);
    AssertEquals('Scaled height', 32, rawThumb.Height);

    // Frame into a 48x48 icon box with borders and padding
    framedThumb := TThumbnailGenerator.FrameThumbnail(rawThumb, 48, 48, badge, False);
    AssertNotNull('Framed thumbnail not nil', framedThumb);
    try
      AssertEquals('Framed box width', 48, framedThumb.Width);
      AssertEquals('Framed box height', 48, framedThumb.Height);
    finally
      framedThumb.Free();
    end;
  finally
    rawThumb.Free();
  end;
end;

procedure TThumbnailGeneratorTest.TestGetOrGenerateThumbnailAndXdgCacheIntegration();
var
  srcPath: string;
  img, resultImg: TFloriaImage;
  badge: TThumbnailBadge;
  st: Stat;
  thumbPath: string;
begin
  srcPath := FTestDir + '/sample_img.png';

  img := TFloriaImage.Create(80, 80, fpfBGRA32);
  try
    img.Clear(0, 180, 220, 255);
    SaveThumbnailPng(srcPath, img, 'file://' + srcPath, 1710000000);
  finally
    img.Free();
  end;

  fpStat(PAnsiChar(srcPath), st);

  // First call generates and caches
  resultImg := TThumbnailGenerator.GetOrGenerateThumbnail(srcPath, st.st_mtime, 48, False, badge);
  AssertNotNull('Generated thumbnail not nil', resultImg);
  try
    AssertEquals('Thumbnail width', 48, resultImg.Width);
    AssertEquals('Thumbnail height', 48, resultImg.Height);

    // Check that XDG cache file was written
    thumbPath := GetThumbnailPath(srcPath, tsNormal);
    AssertTrue('XDG thumbnail cache file exists', FileExists(thumbPath));
    AssertTrue('XDG thumbnail is valid', IsThumbnailValid(thumbPath, st.st_mtime));
  finally
    resultImg.Free();
  end;

  // Second call loads from cache
  resultImg := TThumbnailGenerator.GetOrGenerateThumbnail(srcPath, st.st_mtime, 48, False, badge);
  AssertNotNull('Cached thumbnail not nil', resultImg);
  try
    AssertEquals('Cached thumbnail width', 48, resultImg.Width);
    AssertEquals('Cached thumbnail height', 48, resultImg.Height);
  finally
    resultImg.Free();
  end;
end;

initialization
  RegisterTest(TThumbnailGeneratorTest);

end.