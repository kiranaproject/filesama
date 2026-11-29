// filesama.thumbnail.xdg.test.pas — tests for XDG thumbnail caching and PNG metadata
// Copyright (c) 2026 Dio Affriza — SPDX-License-Identifier: MPL-2.0

unit FileSama.Thumbnail.Xdg.Test;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpcunit, testregistry,
  Floria.Image.Core,
  FileSama.Thumbnail.Xdg;

type
  TThumbnailXdgTest = class(TTestCase)
  private
    FTestDir: string;
  protected
    procedure SetUp(); override;
    procedure TearDown(); override;
  published
    procedure TestUriCanonicalizationAndMd5();
    procedure TestThumbnailPaths();
    procedure TestSaveThumbnailPngAndMetadataParsing();
    procedure TestThumbnailFailureRecording();
  end;

implementation

procedure TThumbnailXdgTest.SetUp();
begin
  FTestDir := '/tmp/filesama_xdg_test_' + IntToStr(GetProcessID());
  CreateDir(FTestDir);
end;

procedure TThumbnailXdgTest.TearDown();
begin
  if DirectoryExists(FTestDir) then
  begin
    DeleteFile(FTestDir + '/test_thumb.png');
    DeleteFile(FTestDir + '/source_file.png');
    RemoveDir(FTestDir);
  end;
end;

procedure TThumbnailXdgTest.TestUriCanonicalizationAndMd5();
var
  uri, hashStr: string;
begin
  // Canonical URI format check
  uri := CanonicalizeUri('/tmp/my photo.png');
  AssertEquals('URI starts with file://', 'file:///tmp/my%20photo.png', uri);

  // MD5 check
  hashStr := CalculateUriMd5('file:///test.png');
  AssertEquals('Known MD5 hash calculation', 'af515bf7afbf8d870acf72a8b7d91a17', hashStr);
end;

procedure TThumbnailXdgTest.TestThumbnailPaths();
var
  pathNormal, pathLarge, pathFail: string;
begin
  pathNormal := GetThumbnailPath('/tmp/test.png', tsNormal);
  pathLarge := GetThumbnailPath('/tmp/test.png', tsLarge);
  pathFail := GetThumbnailFailPath('/tmp/test.png');

  AssertTrue('Normal path contains thumbnails/normal', Pos('/thumbnails/normal/', pathNormal) > 0);
  AssertTrue('Normal path ends with .png', Copy(pathNormal, Length(pathNormal) - 3, 4) = '.png');

  AssertTrue('Large path contains thumbnails/large', Pos('/thumbnails/large/', pathLarge) > 0);
  AssertTrue('Large path ends with .png', Copy(pathLarge, Length(pathLarge) - 3, 4) = '.png');

  AssertTrue('Fail path contains thumbnails/fail', Pos('/thumbnails/fail/', pathFail) > 0);
  AssertTrue('Fail path ends with .png', Copy(pathFail, Length(pathFail) - 3, 4) = '.png');
end;

procedure TThumbnailXdgTest.TestSaveThumbnailPngAndMetadataParsing();
var
  img: TFloriaImage;
  outPath: string;
  expectedMTime: Int64;
  parsedMTime: Int64;
begin
  outPath := FTestDir + '/test_thumb.png';
  expectedMTime := 1712345678;

  img := TFloriaImage.Create(16, 16, fpfBGRA32);
  try
    img.Clear(30, 144, 255, 255); // Dodger blue
    SaveThumbnailPng(outPath, img, 'file:///tmp/source.png', expectedMTime);
  finally
    img.Free();
  end;

  AssertTrue('Thumbnail PNG file was written', FileExists(outPath));

  // Parse Thumb::MTime metadata chunk
  parsedMTime := ReadPngThumbnailMTime(outPath);
  AssertEquals('Parsed Thumb::MTime matches expected', expectedMTime, parsedMTime);

  // Validate cache freshness
  AssertTrue('Thumbnail is valid for identical MTime', IsThumbnailValid(outPath, expectedMTime));
  AssertFalse('Thumbnail is invalid for modified MTime', IsThumbnailValid(outPath, expectedMTime + 10));
end;

procedure TThumbnailXdgTest.TestThumbnailFailureRecording();
var
  testSourceFile: string;
  expectedMTime: Int64;
begin
  testSourceFile := FTestDir + '/source_file.png';
  expectedMTime := 1712345678;

  // Record failure
  RecordThumbnailFailure(testSourceFile, expectedMTime);
  AssertTrue('Failure record is recognized as valid', IsThumbnailFailValid(testSourceFile, expectedMTime));
  AssertFalse('Failure record is stale when source file has newer MTime', IsThumbnailFailValid(testSourceFile, expectedMTime + 5));

  // Clear failure
  ClearThumbnailFailure(testSourceFile);
  AssertFalse('Failure record is cleared', IsThumbnailFailValid(testSourceFile, expectedMTime));
end;

initialization
  RegisterTest(TThumbnailXdgTest);

end.