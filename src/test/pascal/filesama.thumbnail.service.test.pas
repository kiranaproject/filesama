// filesama.thumbnail.service.test.pas — tests for thumbnail service, LRU caching, and listeners
// Copyright (c) 2026 Dio Affriza — SPDX-License-Identifier: MPL-2.0

unit FileSama.Thumbnail.Service.Test;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpcunit, testregistry,
  Floria.Image.Core,
  ftpas.types, ftpas.api, ftpas.canvas,
  FileSama.Thumbnail.Service;

type
  TThumbnailServiceTest = class(TTestCase)
  private
    FService: TThumbnailService;
    FNotifiedPath: string;
    FNotifiedCount: Integer;
    procedure HandleThumbnailReady(const AFilePath: string; ABitmap: TFtBitmap);
  protected
    procedure SetUp(); override;
    procedure TearDown(); override;
  published
    procedure TestServiceCreationAndLRUCache();
    procedure TestQueueCancellation();
    procedure TestListenerRegistrationAndNotification();
  end;

implementation

procedure TThumbnailServiceTest.SetUp();
begin
  if not FtIsLibLoaded() then
    FtLoadLib();
  FService := TThumbnailService.Create(2); // Small capacity 2 for LRU testing
  FNotifiedPath := '';
  FNotifiedCount := 0;
end;

procedure TThumbnailServiceTest.TearDown();
begin
  if FService <> nil then
  begin
    FService.Free();
    FService := nil;
  end;
end;

procedure TThumbnailServiceTest.HandleThumbnailReady(const AFilePath: string; ABitmap: TFtBitmap);
begin
  FNotifiedPath := AFilePath;
  Inc(FNotifiedCount);
end;

procedure TThumbnailServiceTest.TestServiceCreationAndLRUCache();
var
  img: TFloriaImage;
  bmp1, bmp2, bmp3: TFtBitmap;
begin
  img := TFloriaImage.Create(16, 16, fpfBGRA32);
  try
    img.Clear(255, 0, 0, 255);
    bmp1 := TFtBitmap.CreateFromBGRA(img.PixelBuffer, 16, 16);
    bmp2 := TFtBitmap.CreateFromBGRA(img.PixelBuffer, 16, 16);
    bmp3 := TFtBitmap.CreateFromBGRA(img.PixelBuffer, 16, 16);
  finally
    img.Free();
  end;

  // Cache bmp1 and bmp2 (fills capacity of 2)
  FService.PutCachedBitmap('/path/file1.png@48@100', bmp1);
  FService.PutCachedBitmap('/path/file2.png@48@100', bmp2);

  AssertSame('Bitmap 1 found in cache', bmp1, FService.GetCachedBitmap('/path/file1.png', 48, 100));
  AssertSame('Bitmap 2 found in cache', bmp2, FService.GetCachedBitmap('/path/file2.png', 48, 100));

  // Access bmp1 so bmp2 becomes LRU (oldest)
  AssertNotNull('Access bmp1', FService.GetCachedBitmap('/path/file1.png', 48, 100));

  // Insert bmp3: should evict bmp2 (the oldest)
  FService.PutCachedBitmap('/path/file3.png@48@100', bmp3);

  AssertSame('Bitmap 1 still cached', bmp1, FService.GetCachedBitmap('/path/file1.png', 48, 100));
  AssertSame('Bitmap 3 cached', bmp3, FService.GetCachedBitmap('/path/file3.png', 48, 100));
  AssertNull('Bitmap 2 was evicted', FService.GetCachedBitmap('/path/file2.png', 48, 100));
end;

procedure TThumbnailServiceTest.TestQueueCancellation();
var
  initialGen: Integer;
begin
  initialGen := FService.GenerationId;
  FService.CancelPending();
  AssertTrue('GenerationId incremented on cancel', FService.GenerationId > initialGen);
end;

procedure TThumbnailServiceTest.TestListenerRegistrationAndNotification();
var
  img: TFloriaImage;
  bmp: TFtBitmap;
begin
  img := TFloriaImage.Create(16, 16, fpfBGRA32);
  try
    img.Clear(0, 255, 0, 255);
    bmp := TFtBitmap.CreateFromBGRA(img.PixelBuffer, 16, 16);
  finally
    img.Free();
  end;

  try
    // Register listener
    FService.RegisterListener(@HandleThumbnailReady);

    // Notify
    FService.NotifyListeners('/tmp/test_notify.png', bmp);
    AssertEquals('Listener was called', 1, FNotifiedCount);
    AssertEquals('Notified path matches', '/tmp/test_notify.png', FNotifiedPath);

    // Unregister
    FService.UnregisterListener(@HandleThumbnailReady);
    FService.NotifyListeners('/tmp/test_notify.png', bmp);
    AssertEquals('Listener was not called after unregistering', 1, FNotifiedCount);
  finally
    bmp.Free();
  end;
end;

initialization
  RegisterTest(TThumbnailServiceTest);

end.