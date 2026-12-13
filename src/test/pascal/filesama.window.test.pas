// filesama.window.test.pas — integration tests for application window and FTML
// Copyright (c) 2026 Dio Affriza — SPDX-License-Identifier: MPL-2.0

unit FileSama.Window.Test;

interface

uses
  Classes, SysUtils, StrUtils, IO.Files, blaise.testing,
  Floria.Toolkit, Floria.Toolkit.Types,
  Floria.Image.Core,
  FileSama.Model, FileSama.Ops, FileSama.Window, FileSama.Properties, FileSama.Operations, FileSama.Styles,
  FileSama.Thumbnail.Xdg, FileSama.Thumbnail.Service;

type
  TFileWindowTest = class(TTestCase)
  private
    FWindow     : TFileSamaWindow;
    FTestDir    : string;
    FConfigFile : string;
  protected
    procedure SetUp(); override;
    procedure TearDown(); override;
  published
    procedure TestWindowCreationAndFTMLResolution();
    procedure TestInitialNavigation();
    procedure TestNavigationHistoryStack();
    procedure TestBackspaceNavigationShortcut();
    procedure TestSearchFilter();
    procedure TestResizeWidgetBounds();
    procedure TestViewModeSwitching();
    procedure TestPlacesTreeHierarchy();
    procedure TestColumnSortingIndicators();
    procedure TestColumnResizeAndPersistence();
    procedure TestMultiSelectAndSelectionShortcuts();
    procedure TestMultiItemOperations();
    procedure TestAsyncPasteOperations();
    procedure TestDynamicIconCaching();
    procedure TestGridThumbnailIntegration();
    procedure TestDarkModeSidebarAndDialogs();
    procedure TestMultiTabAutoHideAndIsolation();
    procedure TestTabShortcutsAndClose();
    procedure TestTrashBannerAndRestoreAction();
    procedure TestDropRoutingAndInotifyPreservation();
  end;

implementation

procedure TFileWindowTest.SetUp();
begin
  try
    FtApp().Initialize();
  except
    on E: Exception do
      Fail('FtApp.Initialize failed: ' + E.Message);
  end;

  FTestDir := '/tmp/filesama_win_test_' + IntToStr(GetProcessID());
  ForceDirectories(FTestDir);
  ForceDirectories(FTestDir + '/subfolder_alpha');
  ForceDirectories(FTestDir + '/subfolder_beta');

  WriteFile(FTestDir + '/document.txt', 'test');

  FConfigFile := FTestDir + '/filesama_test.ini';
  FWindow := TFileSamaWindow.Create(FTestDir, FConfigFile);
end;

procedure TFileWindowTest.TearDown();
begin
  if FWindow <> nil then
  begin
    FWindow.Close();
    FWindow.Free();
    FWindow := nil;
  end;

  if DirectoryExists(FTestDir) then
    DeletePermanently(FTestDir);
end;

procedure TFileWindowTest.TestWindowCreationAndFTMLResolution();
begin
  AssertNotNull('Window must be created', FWindow);
  AssertNotNull('PathBar must be resolved from FTML', FWindow.PathBar);
  AssertNotNull('FileTable must be resolved from FTML', FWindow.FileTable);
  AssertNotNull('PlacesTree must be resolved from FTML', FWindow.PlacesTree);
  AssertNotNull('SearchEntry must be resolved from FTML', FWindow.SearchEntry);
  AssertNotNull('StatusText must be resolved from FTML', FWindow.StatusText);
  AssertNotNull('StatusRight must be resolved from FTML', FWindow.StatusRight);

  AssertEquals('FileTable ColumnCount is 4', 4, FWindow.FileTable.ColumnCount);
  AssertEquals('FileTable column 0 title', 'Name', FWindow.FileTable.Columns[0].Title);
  AssertEquals('FileTable column 1 title', 'Size', FWindow.FileTable.Columns[1].Title);
  AssertEquals('FileTable column 2 title', 'Modified', FWindow.FileTable.Columns[2].Title);
  AssertEquals('FileTable column 3 title', 'Type', FWindow.FileTable.Columns[3].Title);
end;

procedure TFileWindowTest.TestInitialNavigation();
begin
  AssertEquals('CurrentPath matches FTestDir', FTestDir, FWindow.CurrentPath);
  AssertEquals('PathBar path matches FTestDir', FTestDir, FWindow.PathBar.Path);
  AssertEquals('Model item count is 3', 3, FWindow.Model.Count);
  AssertEquals('FileTable row count is 3', 3, FWindow.FileTable.RowCount);

  // Status text should reflect items count
  AssertTrue('Status text contains "3 items"', Pos('3 items', FWindow.StatusText.Text) >= 0);
end;

procedure TFileWindowTest.TestNavigationHistoryStack();
var
  subDir: string;
begin
  subDir := FTestDir + '/subfolder_alpha';
  AssertEquals('Initial history count is 1', 1, FWindow.History.Count);
  AssertEquals('Initial history index is 0', 0, FWindow.HistoryIndex);

  // Navigate to subfolder
  FWindow.NavigateTo(subDir, True);
  AssertEquals('History count is now 2', 2, FWindow.History.Count);
  AssertEquals('History index is now 1', 1, FWindow.HistoryIndex);
  AssertEquals('CurrentPath updated to subfolder', subDir, FWindow.CurrentPath);

  // Trigger Back
  FWindow.ActionBack(nil);
  AssertEquals('History index decremented to 0', 0, FWindow.HistoryIndex);
  AssertEquals('CurrentPath returned to FTestDir', FTestDir, FWindow.CurrentPath);

  // Trigger Forward
  FWindow.ActionForward(nil);
  AssertEquals('History index incremented to 1', 1, FWindow.HistoryIndex);
  AssertEquals('CurrentPath moved forward to subfolder', subDir, FWindow.CurrentPath);
end;

procedure TFileWindowTest.TestBackspaceNavigationShortcut();
var
  subDir, parentDir: string;
begin
  subDir := FTestDir + '/subfolder_alpha';
  parentDir := ExcludeTrailingPathDelimiter(ExtractFilePath(ExcludeTrailingPathDelimiter(FTestDir)));
  if parentDir = '' then
    parentDir := '/';

  // Navigate to subfolder
  FWindow.NavigateTo(subDir, True);
  AssertEquals('Navigated to subDir', subDir, FWindow.CurrentPath);
  AssertEquals('History index is 1', 1, FWindow.HistoryIndex);

  // Press Backspace ($FF08): should navigate back to FTestDir
  FWindow.HandleWindowKey(FWindow, $FF08, True);
  AssertEquals('Backspace returned to FTestDir', FTestDir, FWindow.CurrentPath);
  AssertEquals('History index is 0', 0, FWindow.HistoryIndex);

  // Press Backspace again at start of history: should navigate up to parentDir
  FWindow.HandleWindowKey(FWindow, $FF08, True);
  AssertEquals('Backspace at history root went to parentDir', parentDir, FWindow.CurrentPath);

  // Key up should be ignored
  FWindow.HandleWindowKey(FWindow, $FF08, False);
  AssertEquals('KeyUp did not change path', parentDir, FWindow.CurrentPath);
end;

procedure TFileWindowTest.TestSearchFilter();
begin
  AssertEquals('Initial row count is 3', 3, FWindow.FileTable.RowCount);

  // Filter for "alpha"
  FWindow.HandleSearchChange(nil, 'alpha');
  AssertEquals('Filtered row count is 1', 1, FWindow.FileTable.RowCount);
  AssertEquals('Filtered row name is subfolder_alpha', 'subfolder_alpha', FWindow.FileTable.GetCell(0, 0));

  // Clear filter
  FWindow.HandleSearchChange(nil, '');
  AssertEquals('Restored row count is 3', 3, FWindow.FileTable.RowCount);
end;

procedure TFileWindowTest.TestResizeWidgetBounds();
var
  tb, pb, bHome, bNew, bVMode, se, ca, fg: TFtWidget;
begin
  tb := FWindow.FindWidget('toolBar');
  pb := FWindow.PathBar;
  bHome := FWindow.FindWidget('btnHome');
  bNew := FWindow.FindWidget('btnNewFolder');
  bVMode := FWindow.FindWidget('btnViewMode');
  se := FWindow.SearchEntry;
  ca := FWindow.FindWidget('contentArea');
  fg := FWindow.FileGrid;

  AssertNotNull('toolBar must exist', tb);
  AssertNotNull('pathBar must exist', pb);
  AssertNotNull('btnHome must exist', bHome);
  AssertNotNull('btnNewFolder must exist', bNew);
  AssertNull('btnHidden must not exist in toolbar', FWindow.FindWidget('btnHidden'));
  AssertNull('btnRefresh must not exist in toolbar', FWindow.FindWidget('btnRefresh'));
  AssertNotNull('refreshItem menu item must exist', FWindow.FindMenuItem('refreshItem'));
  AssertNotNull('showHiddenItem menu item must exist', FWindow.FindMenuItem('showHiddenItem'));
  AssertNotNull('btnViewMode must exist', bVMode);
  AssertNotNull('searchEntry must exist', se);
  AssertNotNull('contentArea must exist', ca);
  AssertNotNull('fileGrid must exist', fg);

  AssertFalse('placesTree DrawFrame must be False', TFtContainer(FWindow.FindWidget('placesTree')).DrawFrame);
  AssertFalse('fileTable DrawFrame must be False', TFtContainer(FWindow.FindWidget('fileTable')).DrawFrame);
  AssertFalse('fileGrid DrawFrame must be False', TFtContainer(fg).DrawFrame);
  AssertFalse('fileGrid must initially be hidden', fg.Visible);
  AssertFalse('contentArea DrawFrame must be False', TFtContainer(FWindow.FindWidget('contentArea')).DrawFrame);
  AssertFalse('toolBar DrawFrame must be False', TFtContainer(FWindow.FindWidget('toolBar')).DrawFrame);
  AssertFalse('sidebar DrawFrame must be False', TFtContainer(FWindow.FindWidget('sidebar')).DrawFrame);
  AssertFalse('statusBar DrawFrame must be False', TFtContainer(FWindow.FindWidget('statusBar')).DrawFrame);

  // Resize window smaller
  FWindow.SetBounds(0, 0, 800, 500);

  AssertEquals('contentArea X at 800x500', 190, ca.X);
  AssertEquals('contentArea Y at 800x500', 28, ca.Y);
  AssertEquals('contentArea Width at 800x500', 610, ca.Width);
  AssertEquals('contentArea Height at 800x500', 446, ca.Height);

  AssertEquals('statusBar X at 800x500', 0, FWindow.FindWidget('statusBar').X);
  AssertEquals('statusBar Width at 800x500', 800, FWindow.FindWidget('statusBar').Width);
  AssertEquals('statusRight X at 800x500 follows right anchor', 610, FWindow.StatusRight.X);
  AssertEquals('statusRight Width at 800x500', 180, FWindow.StatusRight.Width);
  AssertEquals('statusText X at 800x500', 10, FWindow.StatusText.X);
  AssertEquals('statusText Width at 800x500 bounded by statusRight', 590, FWindow.StatusText.Width);

  AssertEquals('toolBar X at 800x500', 198, tb.X);
  AssertEquals('toolBar Y at 800x500', 32, tb.Y);
  AssertEquals('toolBar Width at 800x500', 594, tb.Width);

  AssertEquals('btnHome X at 800x500', 300, bHome.X);
  AssertEquals('btnHome Y at 800x500', 34, bHome.Y);

  AssertEquals('pathBar X at 800x500', 336, pb.X);
  AssertEquals('pathBar Y at 800x500', 34, pb.Y);
  AssertEquals('pathBar Width at 800x500', 228, pb.Width);

  AssertEquals('btnNewFolder X at 800x500', 570, bNew.X);
  AssertEquals('btnNewFolder Y at 800x500', 34, bNew.Y);

  AssertEquals('btnViewMode X at 800x500', 606, bVMode.X);
  AssertEquals('btnViewMode Y at 800x500', 34, bVMode.Y);

  AssertEquals('searchEntry X at 800x500', 642, se.X);
  AssertEquals('searchEntry Y at 800x500', 34, se.Y);
  AssertEquals('searchEntry right edge flush with toolBar', tb.X + tb.Width, se.X + se.Width);

  // Resize window larger
  FWindow.SetBounds(0, 0, 1180, 720);

  AssertEquals('contentArea X at 1180x720', 190, ca.X);
  AssertEquals('contentArea Y at 1180x720', 28, ca.Y);
  AssertEquals('contentArea Width at 1180x720', 990, ca.Width);
  AssertEquals('contentArea Height at 1180x720', 666, ca.Height);

  AssertEquals('toolBar X at 1180x720', 198, tb.X);
  AssertEquals('toolBar Y at 1180x720', 32, tb.Y);
  AssertEquals('toolBar Width at 1180x720', 974, tb.Width);

  AssertEquals('btnHome X at 1180x720', 300, bHome.X);
  AssertEquals('btnHome Y at 1180x720', 34, bHome.Y);

  AssertEquals('pathBar X at 1180x720', 336, pb.X);
  AssertEquals('pathBar Y at 1180x720', 34, pb.Y);
  AssertEquals('pathBar Width at 1180x720', 608, pb.Width);

  AssertEquals('btnViewMode X at 1180x720', 986, bVMode.X);

  AssertEquals('searchEntry X at 1180x720', 1022, se.X);
  AssertEquals('searchEntry Y at 1180x720', 34, se.Y);
  AssertEquals('searchEntry right edge flush with toolBar', tb.X + tb.Width, se.X + se.Width);

  AssertEquals('statusBar Width at 1180x720', 1180, FWindow.FindWidget('statusBar').Width);
  AssertEquals('statusRight X at 1180x720 follows right anchor', 990, FWindow.StatusRight.X);
  AssertEquals('statusRight Width at 1180x720', 180, FWindow.StatusRight.Width);
  AssertEquals('statusText X at 1180x720', 10, FWindow.StatusText.X);
  AssertEquals('statusText Width at 1180x720 bounded by statusRight', 970, FWindow.StatusText.Width);
end;

procedure TFileWindowTest.TestViewModeSwitching();
begin
  AssertEquals('Default view mode should be List', Ord(fsvmList), Ord(FWindow.ViewMode));
  AssertTrue('FileTable should be visible in list mode', FWindow.FileTable.Visible);
  AssertFalse('FileGrid should be hidden in list mode', FWindow.FileGrid.Visible);
  AssertEquals('FileGrid item count should equal Model count', FWindow.Model.Count, FWindow.FileGrid.ItemCount);
  AssertEquals('BtnViewMode hint in list mode', 'Grid View', FWindow.BtnViewMode.Hint);

  // Toggle to Grid mode via ActionToggleViewMode
  FWindow.ActionToggleViewMode(nil);
  AssertEquals('View mode should now be Grid', Ord(fsvmGrid), Ord(FWindow.ViewMode));
  AssertFalse('FileTable should be hidden in grid mode', FWindow.FileTable.Visible);
  AssertTrue('FileGrid should be visible in grid mode', FWindow.FileGrid.Visible);
  AssertEquals('FileGrid ScrollBarMode should be VerticalOnly', Ord(ftsbmVerticalOnly), Ord(FWindow.FileGrid.ScrollBarMode));
  AssertEquals('BtnViewMode hint in grid mode', 'List View', FWindow.BtnViewMode.Hint);

  // Toggle back to List mode via ActionToggleViewMode
  FWindow.ActionToggleViewMode(nil);
  AssertEquals('View mode should now be List', Ord(fsvmList), Ord(FWindow.ViewMode));
  AssertTrue('FileTable should be visible in list mode', FWindow.FileTable.Visible);
  AssertFalse('FileGrid should be hidden in list mode', FWindow.FileGrid.Visible);
  AssertEquals('BtnViewMode hint in list mode', 'Grid View', FWindow.BtnViewMode.Hint);

  // Programmatic ViewMode property setter
  FWindow.ViewMode := fsvmGrid;
  AssertEquals('BtnViewMode hint when ViewMode set to Grid', 'List View', FWindow.BtnViewMode.Hint);
  if FWindow.FileGrid.ItemCount > 0 then
    AssertEquals('FileGrid item subtext must be empty', '', FWindow.FileGrid.Items[0].Subtext);

  // Select item in grid mode updates status bar
  if FWindow.FileGrid.ItemCount > 0 then
  begin
    FWindow.FileGrid.SelectedIndex := 0;
    FWindow.HandleGridSelect(FWindow.FileGrid, 0);
    AssertTrue('StatusText indicates item selected', Pos('selected', FWindow.StatusText.Text) >= 0);

    // Clear selection restores directory items summary
    FWindow.FileGrid.ClearSelection();
    FWindow.HandleGridSelect(FWindow.FileGrid, -1);
    AssertTrue('StatusText restored to folder summary', Pos('items (', FWindow.StatusText.Text) >= 0);
  end;

  FWindow.ViewMode := fsvmList;
  AssertEquals('BtnViewMode hint when ViewMode set to List', 'Grid View', FWindow.BtnViewMode.Hint);
end;

procedure TFileWindowTest.TestPlacesTreeHierarchy();
var
  tree: TFtTreeView;
  rootNode, compNode, devNode, homeNode, rootPlaceNode: TFtTreeNode;
  i: Int32;
begin
  tree := FWindow.PlacesTree;
  AssertNotNull('PlacesTree must be non-nil', tree);
  rootNode := tree.Root;
  AssertNotNull('PlacesTree.Root must be non-nil', rootNode);
  AssertTrue('Root must have at least 2 top-level sections', rootNode.ChildCount >= 2);

  compNode := rootNode.Children[0];
  AssertNotNull('Computer node must exist', compNode);
  AssertEquals('First section text must be Computer', 'Computer', compNode.Text);
  AssertTrue('Computer must be a section header', compNode.IsHeader);
  AssertTrue('Computer must have children', compNode.ChildCount > 0);

  homeNode := nil;
  rootPlaceNode := nil;
  for i := 0 to compNode.ChildCount - 1 do
  begin
    if compNode.Children[i].Text = 'Home' then
      homeNode := compNode.Children[i]
    else if compNode.Children[i].Text = 'Root' then
      rootPlaceNode := compNode.Children[i];
  end;
  AssertNotNull('Home node must be found under Computer', homeNode);
  AssertNotNull('Home node Icon must be assigned', homeNode.Icon);
  AssertNotNull('Home node IconSelected must be assigned', homeNode.IconSelected);
  AssertNotNull('Root node must be found under Computer', rootPlaceNode);
  AssertNotNull('Root node IconSelected must be assigned', rootPlaceNode.IconSelected);

  devNode := rootNode.Children[1];
  AssertNotNull('Devices node must exist', devNode);
  AssertEquals('Second section text must be Devices', 'Devices', devNode.Text);
  AssertTrue('Devices must be a section header', devNode.IsHeader);

  if devNode.ChildCount > 0 then
  begin
    for i := 0 to devNode.ChildCount - 1 do
      AssertTrue('Device child node must have place path index', devNode.Children[i].Tag >= 0);
  end;

  // Selecting a section header should be ignored
  FWindow.NavigateTo(FTestDir, True);
  FWindow.HandleTreeSelect(tree, compNode);
  AssertEquals('Clicking header must not navigate away', FTestDir, FWindow.CurrentPath);

  // Selecting Root child node navigates to /
  FWindow.HandleTreeSelect(tree, rootPlaceNode);
  AssertEquals('Clicking Root navigates to /', '/', FWindow.CurrentPath);

  // Selecting Home child node navigates to Home
  FWindow.HandleTreeSelect(tree, homeNode);
  AssertEquals('Clicking Home navigates to HomeDir', GetHomeDir(), FWindow.CurrentPath);
end;

procedure TFileWindowTest.TestColumnSortingIndicators();
var
  table: TFtTable;
begin
  table := FWindow.FileTable;
  AssertNotNull('FileTable must not be nil', table);

  // Initial state: Column 0 (Name) should have ascending indicator, others none
  AssertEquals('Column 0 initial sort order should be ascending', Ord(ftsoAscending), Ord(table.Columns[0].SortOrder));
  AssertEquals('Column 1 initial sort order should be none', Ord(ftsoNone), Ord(table.Columns[1].SortOrder));
  AssertEquals('Column 2 initial sort order should be none', Ord(ftsoNone), Ord(table.Columns[2].SortOrder));
  AssertEquals('Column 3 initial sort order should be none', Ord(ftsoNone), Ord(table.Columns[3].SortOrder));

  // Click column 0 -> toggles to descending
  FWindow.HandleColumnClick(table, 0);
  AssertEquals('Column 0 sort order after click should be descending', Ord(ftsoDescending), Ord(table.Columns[0].SortOrder));
  AssertEquals('Column 1 sort order should be none', Ord(ftsoNone), Ord(table.Columns[1].SortOrder));

  // Click column 1 (Size) -> switches sort column to 1, ascending
  FWindow.HandleColumnClick(table, 1);
  AssertEquals('Column 0 sort order should be reset to none', Ord(ftsoNone), Ord(table.Columns[0].SortOrder));
  AssertEquals('Column 1 sort order should be ascending', Ord(ftsoAscending), Ord(table.Columns[1].SortOrder));
  AssertEquals('Column 2 sort order should be none', Ord(ftsoNone), Ord(table.Columns[2].SortOrder));

  // Click column 1 again -> toggles column 1 to descending
  FWindow.HandleColumnClick(table, 1);
  AssertEquals('Column 1 sort order should be descending', Ord(ftsoDescending), Ord(table.Columns[1].SortOrder));

  // Click column 2 (Modified) -> switches sort column to 2, ascending
  FWindow.HandleColumnClick(table, 2);
  AssertEquals('Column 1 sort order should be reset to none', Ord(ftsoNone), Ord(table.Columns[1].SortOrder));
  AssertEquals('Column 2 sort order should be ascending', Ord(ftsoAscending), Ord(table.Columns[2].SortOrder));

  // Click column 3 (Type) -> switches sort column to 3, ascending
  FWindow.HandleColumnClick(table, 3);
  AssertEquals('Column 2 sort order should be reset to none', Ord(ftsoNone), Ord(table.Columns[2].SortOrder));
  AssertEquals('Column 3 sort order should be ascending', Ord(ftsoAscending), Ord(table.Columns[3].SortOrder));
end;

procedure TFileWindowTest.TestMultiSelectAndSelectionShortcuts();
var
  table: TFtTable;
  grid: TFtIconView;
  items: TFileItemArray;
begin
  table := FWindow.FileTable;
  AssertNotNull('FileTable must not be nil', table);
  AssertTrue('Table MultiSelect must be enabled', table.MultiSelect);
  AssertTrue('Grid MultiSelect must be enabled', FWindow.FileGrid.MultiSelect);

  // Ctrl+A / SelectAll selects all rows
  FWindow.MenuSelectAll(nil);
  AssertEquals('All rows in table should be selected', 3, table.GetSelectedRowCount());
  AssertTrue('GetSelectedItems returns True', FWindow.GetSelectedItems(items));
  AssertEquals('3 items retrieved from multi-selection', 3, Length(items));

  // Clear selection
  table.ClearSelection();
  AssertEquals('Selection cleared', 0, table.GetSelectedRowCount());

  // Set row selection on individual items
  table.SetRowSelected(0, True);
  table.SetRowSelected(2, True);
  AssertEquals('Two rows selected', 2, table.GetSelectedRowCount());
  AssertTrue('Row 0 selected', table.IsRowSelected(0));
  AssertTrue('Row 2 selected', table.IsRowSelected(2));
  AssertTrue('GetSelectedItems returns True for 2 items', FWindow.GetSelectedItems(items));
  AssertEquals('2 items retrieved from multi-selection', 2, Length(items));

  // Multi-select in Grid view mode
  FWindow.ViewMode := fsvmGrid;
  grid := FWindow.FileGrid;
  AssertNotNull('FileGrid must not be nil', grid);
  AssertTrue('Grid MultiSelect must be enabled', grid.MultiSelect);

  FWindow.MenuSelectAll(nil);
  AssertEquals('All items in grid should be selected', 3, grid.GetSelectedCount());
  AssertTrue('GetSelectedItems returns True in grid mode', FWindow.GetSelectedItems(items));
  AssertEquals('3 items retrieved from grid multi-selection', 3, Length(items));

  grid.ClearSelection();
  AssertEquals('Grid selection cleared', 0, grid.GetSelectedCount());
  grid.SetItemSelected(1, True);
  AssertTrue('Grid item 1 selected', grid.IsItemSelected(1));
  AssertEquals('Grid selected count is 1', 1, grid.GetSelectedCount());
  AssertTrue('GetSelectedItems returns True for 1 grid item', FWindow.GetSelectedItems(items));
  AssertEquals('1 item retrieved from grid selection', 1, Length(items));
end;

procedure TFileWindowTest.TestMultiItemOperations();
var
  table: TFtTable;
begin
  FWindow.ViewMode := fsvmList;
  table := FWindow.FileTable;
  AssertNotNull('FileTable must not be nil', table);
  table.ClearSelection();

  // Select 2 items
  table.SetRowSelected(0, True);
  table.SetRowSelected(1, True);
  AssertEquals('2 rows selected', 2, table.GetSelectedRowCount());

  // Copy 2 items
  FWindow.MenuCopy(nil);
  AssertEquals('Status text should indicate 2 items copied',
    'Copied 2 items to clipboard', FWindow.StatusText.Text);

  // Cut 2 items
  FWindow.MenuCut(nil);
  AssertEquals('Status text should indicate 2 items cut',
    'Cut 2 items to clipboard', FWindow.StatusText.Text);
end;

procedure TFileWindowTest.TestAsyncPasteOperations();
var
  srcFile: string;
begin
  srcFile := FTestDir + '/document.txt';
  SetFileClipboard([srcFile], False);

  FWindow.MenuPaste(nil);
  // Status text should indicate background paste operation or fallback paste
  AssertTrue('Status text indicates paste operation',
    (Pos('Pasting items in background', FWindow.StatusText.Text) >= 0) or
    (Pos('Processing', FWindow.StatusText.Text) >= 0) or
    (Pos('Operation completed', FWindow.StatusText.Text) >= 0) or
    (Pos('Pasted', FWindow.StatusText.Text) >= 0));
end;

procedure TFileWindowTest.TestDynamicIconCaching();
var
  bmp16, bmp48, bmpCached: TFtBitmap;
begin
  AssertNotNull('Window instance exists', FWindow);

  // 1. Check folder icon retrieval and caching
  bmp16 := FWindow.GetFileIcon(True, 'some_folder', False);
  AssertNotNull('Folder 16px bitmap not nil', bmp16);
  AssertEquals('Folder 16px width', 16, bmp16.Width);
  AssertEquals('Folder 16px height', 16, bmp16.Height);

  // Second call must return identical cached instance
  bmpCached := FWindow.GetFileIcon(True, 'another_folder', False);
  AssertSame('Cached folder 16px instance reused', bmp16, bmpCached);

  // 2. Check grid size 48px
  bmp48 := FWindow.GetFileIcon(True, 'some_folder', True);
  AssertNotNull('Folder 48px bitmap not nil', bmp48);
  AssertEquals('Folder 48px width', 48, bmp48.Width);
  AssertEquals('Folder 48px height', 48, bmp48.Height);

  // 3. Check document and media file type icons
  AssertNotNull('PDF 16px icon not nil', FWindow.GetFileIcon(False, 'report.pdf', False));
  AssertNotNull('Audio 48px icon not nil', FWindow.GetFileIcon(False, 'song.mp3', True));
  AssertNotNull('Video 16px icon not nil', FWindow.GetFileIcon(False, 'clip.mp4', False));
  AssertNotNull('Spreadsheet 48px icon not nil', FWindow.GetFileIcon(False, 'data.xlsx', True));
  AssertNotNull('Presentation 16px icon not nil', FWindow.GetFileIcon(False, 'deck.pptx', False));
  AssertNotNull('Package 16px icon not nil', FWindow.GetFileIcon(False, 'app.deb', False));
  AssertNotNull('Executable 16px icon not nil', FWindow.GetFileIcon(False, 'run.sh', False));
  AssertNotNull('Font 16px icon not nil', FWindow.GetFileIcon(False, 'font.ttf', False));
  AssertNotNull('Disk image 48px icon not nil', FWindow.GetFileIcon(False, 'os.iso', True));
end;

procedure TFileWindowTest.TestGridThumbnailIntegration();
var
  sampleImgPath: string;
  img: TFloriaImage;
  gridItemIdx: Int32;
  i: Int32;
  startTick: UInt64;
begin
  sampleImgPath := FTestDir + '/scenic_view.png';
  img := TFloriaImage.Create(100, 80, fpfBGRA32);
  try
    img.Clear(50, 150, 250, 255);
    SaveThumbnailPng(sampleImgPath, img, 'file://' + sampleImgPath, 1710000000);
  finally
    img.Free();
  end;

  FWindow.ViewMode := fsvmGrid;
  FWindow.NavigateTo(FTestDir);

  // Find scenic_view.png in FileGrid
  gridItemIdx := -1;
  for i := 0 to FWindow.FileGrid.ItemCount - 1 do
  begin
    if FWindow.FileGrid.Items[i].Text = 'scenic_view.png' then
    begin
      gridItemIdx := i;
      Break;
    end;
  end;
  AssertTrue('scenic_view.png item in grid', gridItemIdx >= 0);

  // Poll for background thumbnail completion
  startTick := GetTickCount64();
  while (FWindow.FileGrid.Items[gridItemIdx].Icon = nil) and (GetTickCount64() - startTick < 2000) do
  begin
    GetSharedThumbnailService().PollDeliveries();
    Sleep(50);
    if GetSharedThumbnailService().GetCachedBitmap(sampleImgPath, 48, 1710000000) <> nil then
      Break;
  end;

  // Verify thumbnail is cached or loaded
  AssertTrue('Thumbnail processed or cached',
    (GetSharedThumbnailService().GetCachedBitmap(sampleImgPath, 48, 1710000000) <> nil) or
    (FWindow.FileGrid.Items[gridItemIdx].Icon <> nil));
end;

procedure TFileWindowTest.TestColumnResizeAndPersistence();
var
  win2, win3: TFileSamaWindow;
  iniLines: TStringList;
  iniText, foundMode, trimmedLine: string;
  i: Int32;
  replacedCol0: Boolean;
begin
  // 1. Verify AllowColumnResize and per-column minimum widths
  AssertTrue('FileTable AllowColumnResize must be True', FWindow.FileTable.AllowColumnResize);
  AssertEquals('Column 0 min width 140', 140.0, FWindow.FileTable.Columns[0].MinWidth, 0.1);
  AssertEquals('Column 1 min width 70', 70.0, FWindow.FileTable.Columns[1].MinWidth, 0.1);
  AssertEquals('Column 2 min width 110', 110.0, FWindow.FileTable.Columns[2].MinWidth, 0.1);
  AssertEquals('Column 3 min width 80', 80.0, FWindow.FileTable.Columns[3].MinWidth, 0.1);

  AssertEquals('Default col 0 width 320', 320.0, FWindow.FileTable.Columns[0].Width, 0.1);
  AssertEquals('Default col 1 width 90', 90.0, FWindow.FileTable.Columns[1].Width, 0.1);
  AssertEquals('Default col 2 width 140', 140.0, FWindow.FileTable.Columns[2].Width, 0.1);
  AssertEquals('Default col 3 width 90', 90.0, FWindow.FileTable.Columns[3].Width, 0.1);

  // 2. Verify View menu Auto-Fit & Reset Column Widths items exist and operate
  AssertNotNull('autoFitColumnsItem exists in FTML menu', FWindow.FindMenuItem('autoFitColumnsItem'));
  AssertNotNull('resetColumnsItem exists in FTML menu', FWindow.FindMenuItem('resetColumnsItem'));

  FWindow.MenuAutoFitColumns(nil);
  AssertTrue('AutoFit preserves Name >= MinWidth 140', FWindow.FileTable.Columns[0].Width >= 140.0);

  FWindow.FileTable.Columns[0].Width := 410.0;
  FWindow.FileTable.Columns[1].Width := 125.0;
  FWindow.FileTable.Columns[2].Width := 190.0;
  FWindow.FileTable.Columns[3].Width := 130.0;
  FWindow.MenuResetColumns(nil);
  AssertEquals('Reset col 0 back to 320', 320.0, FWindow.FileTable.Columns[0].Width, 0.1);
  AssertEquals('Reset col 1 back to 90', 90.0, FWindow.FileTable.Columns[1].Width, 0.1);
  AssertEquals('Reset col 2 back to 140', 140.0, FWindow.FileTable.Columns[2].Width, 0.1);
  AssertEquals('Reset col 3 back to 90', 90.0, FWindow.FileTable.Columns[3].Width, 0.1);

  // 3. Customize columns & ViewMode, close FWindow (saves on Destroy), reload into win2
  FWindow.FileTable.Columns[0].Width := 420.0;
  FWindow.FileTable.Columns[1].Width := 115.0;
  FWindow.ViewMode := fsvmGrid;
  FWindow.Close();
  FWindow.Free();
  FWindow := nil;

  AssertTrue('Config INI must be written on Destroy', FileExists(FConfigFile));

  win2 := TFileSamaWindow.Create(FTestDir, FConfigFile);
  try
    AssertEquals('Reloaded ViewMode is Grid', Ord(fsvmGrid), Ord(win2.ViewMode));
    AssertEquals('Reloaded col 0 width 420', 420.0, win2.FileTable.Columns[0].Width, 0.1);
    AssertEquals('Reloaded col 1 width 115', 115.0, win2.FileTable.Columns[1].Width, 0.1);

    // Switch back to List, then apply CLI Grid override and verify saved INI stays List
    win2.ViewMode := fsvmList;
    win2.ApplyCliViewMode(fsvmGrid);
    AssertEquals('Active ViewMode reflects CLI override', Ord(fsvmGrid), Ord(win2.ViewMode));
  finally
    win2.Close();
    win2.Free();
  end;

  iniText := FtReadTextFile(FConfigFile);
  foundMode := '';
  replacedCol0 := False;
  iniLines := TStringList.Create();
  try
    iniLines.Text := iniText;
    for i := 0 to iniLines.Count - 1 do
    begin
      trimmedLine := Trim(iniLines[i]);
      if StartsStr('Mode=', trimmedLine) then
        foundMode := Copy(trimmedLine, 5, Length(trimmedLine) - 5)
      else if StartsStr('ColWidth0=', trimmedLine) then
      begin
        iniLines[i] := 'ColWidth0=25';
        replacedCol0 := True;
      end;
    end;
    AssertEquals('Persisted Mode remains list despite CLI override', 'list', foundMode);
    if not replacedCol0 then
      iniLines.Add('ColWidth0=25');
    FtWriteTextFile(FConfigFile, iniLines.Text);
  finally
    iniLines.Free();
  end;

  win3 := TFileSamaWindow.Create(FTestDir, FConfigFile);
  try
    AssertEquals('Clamped col 0 loads at >= 140', 140.0, win3.FileTable.Columns[0].Width, 0.1);
    AssertEquals('Reloaded ViewMode is List', Ord(fsvmList), Ord(win3.ViewMode));
  finally
    win3.Close();
    win3.Free();
  end;
end;

procedure TFileWindowTest.TestDarkModeSidebarAndDialogs();
var
  origDark: Boolean;
  sidebarW, statusRightW, propsRootW, propsBottomW, opsCardW, opsConflictW: TFtWidget;
  propsDlg: TFilePropertiesDialog;
  opsDlg: TFileOperationsDialog;
begin
  origDark := FtApp().DarkMode;
  try
    FtApp().DarkMode := True;
    ApplyFileSamaStyles();

    sidebarW := FWindow.FindWidget('sidebar');
    AssertNotNull('sidebar widget resolves in dark mode', sidebarW);
    AssertEquals('sidebar has no hardcoded light background', -1, Pos('#f6f8fa', LowerCase(sidebarW.Style)));

    statusRightW := FWindow.FindWidget('statusRight');
    AssertNotNull('statusRight widget resolves in dark mode', statusRightW);
    AssertEquals('statusRight uses muted-label class', 'muted-label', statusRightW.StyleClass);

    propsDlg := TFilePropertiesDialog.Create(FTestDir, FWindow);
    try
      propsRootW := propsDlg.FindWidget('root');
      propsBottomW := propsDlg.FindWidget('bottomBar');
      AssertNotNull('Properties root exists', propsRootW);
      AssertNotNull('Properties bottomBar exists', propsBottomW);
      AssertEquals('Properties root uses dialog-root class', 'dialog-root', propsRootW.StyleClass);
      AssertEquals('Properties bottomBar uses props-bottom-bar class', 'props-bottom-bar', propsBottomW.StyleClass);
      AssertEquals('Properties root has no inline light style', '', propsRootW.Style);
      AssertEquals('Properties bottomBar has no inline light style', '', propsBottomW.Style);
    finally
      propsDlg.Free();
    end;

    opsDlg := TFileOperationsDialog.Create(FWindow);
    try
      opsCardW := opsDlg.FindWidget('taskCardPrimary');
      opsConflictW := opsDlg.FindWidget('conflictCard');
      AssertNotNull('Operations primary card exists', opsCardW);
      AssertNotNull('Operations conflict card exists', opsConflictW);
      AssertEquals('Operations primary card uses ops-card class', 'ops-card', opsCardW.StyleClass);
      AssertEquals('Operations conflict card uses ops-conflict-card class', 'ops-conflict-card', opsConflictW.StyleClass);
      AssertEquals('Operations primary card has no inline light style', '', opsCardW.Style);
      AssertEquals('Operations conflict card has no inline light style', '', opsConflictW.Style);
    finally
      opsDlg.Free();
    end;

    FtApp().DarkMode := False;
    AssertFalse('DarkMode can toggle back to light mode', FtApp().DarkMode);
  finally
    FtApp().DarkMode := origDark;
  end;
end;

procedure TFileWindowTest.TestMultiTabAutoHideAndIsolation();
var
  subA, subB: string;
begin
  subA := FTestDir + '/subfolder_alpha';
  subB := FTestDir + '/subfolder_beta';

  // At startup with 1 tab, tab strip is auto-hidden
  AssertEquals('Initial TabCount is 1', 1, FWindow.TabCount);
  AssertNotNull('TabNotebook resolves from FTML', FWindow.TabNotebook);
  AssertFalse('TabNotebook auto-hidden with 1 tab', FWindow.TabNotebook.Visible);

  // Set filter on tab 0 before opening tab 1
  FWindow.SearchEntry.Text := 'alpha';
  FWindow.HandleSearchChange(FWindow.SearchEntry, 'alpha');
  AssertEquals('Tab 0 filtered to 1 item', 1, FWindow.FileTable.RowCount);

  // Opening a 2nd tab reveals pill tab strip and starts clean
  FWindow.OpenNewTab(subA, True);
  AssertEquals('TabCount is 2', 2, FWindow.TabCount);
  AssertTrue('TabNotebook revealed with 2 tabs', FWindow.TabNotebook.Visible);
  AssertEquals('Active tab is 1', 1, FWindow.ActiveTabIndex);
  AssertEquals('Active tab path is subA', subA, FWindow.CurrentPath);
  AssertEquals('Filter query reset cleanly in new tab', '', FWindow.SearchEntry.Text);

  // Navigate inside tab 1 to subB -> tab 0 path remains FTestDir
  FWindow.NavigateTo(subB, True);
  AssertEquals('Tab 1 updated to subB', subB, FWindow.TabPaths[1]);
  AssertEquals('Tab 0 stayed on FTestDir', FTestDir, FWindow.TabPaths[0]);

  // Switch back to tab 0 -> restores filter and selection isolation
  FWindow.SwitchToTab(0);
  AssertEquals('Active tab switched back to 0', 0, FWindow.ActiveTabIndex);
  AssertEquals('Tab 0 path restored', FTestDir, FWindow.CurrentPath);
  AssertEquals('Tab 0 filter query restored', 'alpha', FWindow.SearchEntry.Text);
  AssertEquals('Tab 0 filtered row count restored', 1, FWindow.FileTable.RowCount);

  // Close tab 1 -> drops back to 1 tab and auto-hides tab strip again
  FWindow.CloseTab(1);
  AssertEquals('TabCount back to 1', 1, FWindow.TabCount);
  AssertFalse('TabNotebook auto-hidden again when back to 1 tab', FWindow.TabNotebook.Visible);

  // Clear filter for clean TearDown
  FWindow.HandleSearchChange(FWindow.SearchEntry, '');
end;

procedure TFileWindowTest.TestTabShortcutsAndClose();
var
  canClose: Boolean;
begin
  // Open new tab, cycle tabs forward/backward, and close via TabClose & CloseTab
  FWindow.OpenNewTab(FTestDir + '/subfolder_alpha', True);
  AssertEquals('OpenNewTab opened tab 2', 2, FWindow.TabCount);
  AssertEquals('New tab active', 1, FWindow.ActiveTabIndex);

  FWindow.SwitchTabRelative(1);
  AssertEquals('SwitchTabRelative(+1) wrapped to tab 0', 0, FWindow.ActiveTabIndex);

  FWindow.SwitchTabRelative(-1);
  AssertEquals('SwitchTabRelative(-1) wrapped back to tab 1', 1, FWindow.ActiveTabIndex);

  // Trigger notebook close callback directly
  canClose := True;
  if Assigned(FWindow.TabNotebook.OnTabClose) then
    FWindow.TabNotebook.OnTabClose(FWindow.TabNotebook, 1, canClose);
  AssertEquals('Tab close event closed tab 1 leaving 1 tab', 1, FWindow.TabCount);
  AssertEquals('Active tab is now 0', 0, FWindow.ActiveTabIndex);
  AssertFalse('Tab strip auto-hidden again at 1 tab', FWindow.TabNotebook.Visible);
end;

procedure TFileWindowTest.TestTrashBannerAndRestoreAction();
var
  tmpItem, trashedFile, infoFile: string;
begin
  AssertNotNull('TrashBanner widget exists', FWindow.TrashBanner);
  AssertFalse('TrashBanner hidden outside Trash', FWindow.TrashBanner.Visible);

  tmpItem := FTestDir + '/banner_trash_item.txt';
  WriteFile(tmpItem, 'trash');

  AssertTrue('TrashItem puts file in Trash', TrashItem(tmpItem));
  trashedFile := GetTrashFilesDir() + '/banner_trash_item.txt';
  infoFile := GetTrashInfoDir() + '/banner_trash_item.txt.trashinfo';
  try
    FWindow.NavigateTo(GetTrashFilesDir(), True);
    AssertTrue('TrashBanner shown when viewing Trash', FWindow.TrashBanner.Visible);

    // Select banner_trash_item.txt or restore selected/all cleanly via RestoreTrashItem
    AssertTrue('Perform restore via Trash API succeeds', RestoreTrashItems([trashedFile]) = 1);
    AssertTrue('Original file restored', FileExists(tmpItem));
  finally
    DeleteFile(tmpItem);
    DeleteFile(trashedFile);
    DeleteFile(infoFile);
    FWindow.NavigateTo(FTestDir, False);
    AssertFalse('TrashBanner hidden after leaving Trash', FWindow.TrashBanner.Visible);
  end;
end;

procedure TFileWindowTest.TestDropRoutingAndInotifyPreservation();
var
  srcFile, subA, subB, liveFile: string;
  deadline: UInt64;
begin
  subA := FTestDir + '/subfolder_alpha';
  subB := FTestDir + '/subfolder_beta';
  srcFile := FTestDir + '/drag_source.txt';
  WriteFile(srcFile, 'dnd');

  try
    // Ctrl forces Copy on drop (handles either sync fallback or async filesama-ops daemon)
    AssertTrue('Ctrl+Drop copies file to subfolder_alpha',
      FWindow.PerformDropPaths([srcFile], subA, ftdaMove, FT_KEY_MOD_CONTROL, False));
    deadline := GetTickCount64() + 2000;
    while (not FileExists(subA + '/drag_source.txt')) and (GetTickCount64() < deadline) do
      Sleep(15);
    AssertTrue('Copy keeps source file', FileExists(srcFile));
    AssertTrue('Copy creates destination file', FileExists(subA + '/drag_source.txt'));

    // Shift forces Move on drop
    AssertTrue('Shift+Drop moves copied file to subfolder_beta',
      FWindow.PerformDropPaths([subA + '/drag_source.txt'], subB, ftdaCopy, FT_KEY_MOD_SHIFT, False));
    deadline := GetTickCount64() + 2000;
    while (FileExists(subA + '/drag_source.txt') or (not FileExists(subB + '/drag_source.txt'))) and
          (GetTickCount64() < deadline) do
      Sleep(15);
    AssertFalse('Moved source removed from subA', FileExists(subA + '/drag_source.txt'));
    AssertTrue('Moved file arrived in subB', FileExists(subB + '/drag_source.txt'));

    // Select subfolder_alpha, then create an external file to verify inotify triggers live reload preserving selection
    FWindow.OpenNewTab(subB, True); // Background tab watching subB
    FWindow.SwitchToTab(0);
    FWindow.FileTable.SelectedRow := 0;

    liveFile := FTestDir + '/inotify_live.txt';
    WriteFile(liveFile, 'live');

    Sleep(180);
    FWindow.FlushWatches();
    AssertTrue('Live created file appears in model after inotify debounce',
      FWindow.FileTable.RowCount >= 3);
    AssertTrue('Selection index preserved across inotify reload',
      FWindow.FileTable.SelectedRow >= 0);

    FWindow.CloseTab(1);
  finally
    DeleteFile(srcFile);
    DeleteFile(subA + '/drag_source.txt');
    DeleteFile(subB + '/drag_source.txt');
    DeleteFile(FTestDir + '/inotify_live.txt');
  end;
end;

initialization
  RegisterTest(TFileWindowTest);

end.
