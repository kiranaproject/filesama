// filesama.window.pas — main application window and FTML integration
// Copyright (c) 2026 Dio Affriza — SPDX-License-Identifier: MPL-2.0

unit FileSama.Window;

interface

uses
  Classes, SysUtils, Math, StrUtils, Generics.Collections,
  Floria.Toolkit, Floria.Toolkit.Types, floriajs, Floria.Toolkit.FTML,
  FileSama.Res, FileSama.Model, FileSama.Ops, FileSama.Ops.Ipc, FileSama.Properties,
  FileSama.Thumbnail.Service, FileSama.Thumbnail.Generator, FileSama.Styles,
  FileSama.Watch;

type
  TFileSamaViewMode = (fsvmList, fsvmGrid);
  TFileItemArray = array of TFileItem;
  TFileSamaPlaceIconKind = (
    pikHome,
    pikDesktop,
    pikDocuments,
    pikDownloads,
    pikPictures,
    pikMusic,
    pikDrive,
    pikTrash,
    pikVideos,
    pikBookmark
  );

  TFileTabState = class
  public
    CurrentPath     : string;
    History         : TStringList;
    HistoryIndex    : Int32;
    SortColumn      : Int32;
    SortAscending   : Boolean;
    FilterQuery     : string;
    SearchRecursive : Boolean;
    ListScrollX     : Float64;
    ListScrollY     : Float64;
    GridScrollX     : Float64;
    GridScrollY     : Float64;
    SelectedPaths   : array of string;
    NeedsRefresh    : Boolean;
    constructor Create(const APath: string);
    destructor Destroy(); override;
  end;

  TFileSamaWindow = class(TFtFTMLForm)
  private
    FInitialPathArg : string;
    FModel          : TDirectoryModel;
    FHistory        : TStringList;
    FHistoryIndex   : Int32;
    FFilterQuery    : string;
    FNavigating     : Boolean;
    FViewMode       : TFileSamaViewMode;
    FFilteredIndices: array of Int32;
    FOpsClient      : TFileOpsIpcClient;

    // Controls resolved from FTML
    FPathBar        : TFtPathBar;
    FFileTable      : TFtTable;
    FFileGrid       : TFtIconView;
    FPlacesTree     : TFtTreeView;
    FSearchEntry    : TFtTextInput;
    FStatusText     : TFtLabel;
    FStatusRight    : TFtLabel;
    FBtnBack        : TFtButton;
    FBtnForward     : TFtButton;
    FBtnUp          : TFtButton;
    FBtnHome        : TFtButton;
    FBtnNewFolder   : TFtButton;
    FBtnViewMode    : TFtButton;
    FFileContextMenu: TFtContextMenu;

    { Dynamic icon bitmap cache }
    FIconCache          : TDictionary<string, TFtBitmap>;
    FPlaceIcons         : array[TFileSamaPlaceIconKind] of TFtBitmap;
    FPlaceIconsDark     : array[TFileSamaPlaceIconKind] of TFtBitmap;
    FPlaceIconsSelected : array[TFileSamaPlaceIconKind] of TFtBitmap;
    FPlacePaths         : TList<string>;
    FSearchRecursive    : Boolean;
    FConfigPath         : string;
    FPersistedViewMode  : TFileSamaViewMode;

    // Multi-tab, contextual Trash banner, inotify watcher, and XDND state
    FTabNotebook          : TFtNotebook;
    FTabs                 : TList<TFileTabState>;
    FActiveTabIndex       : Int32;
    FTabSwitching         : Boolean;
    FLastTabStripShown    : Boolean;
    FLastTrashBannerShown : Boolean;
    FTrashBanner          : TFtContainer;
    FTrashBannerLabel     : TFtLabel;
    FBtnTrashRestore      : TFtButton;
    FBtnTrashEmpty        : TFtButton;
    FPlacesContextMenu    : TFtContextMenu;
    FPlacesCtxTargetPath  : string;
    FPlacesCtxIsTrash     : Boolean;
    FDndAskMenu           : TFtContextMenu;
    FPendingAskSources    : array of string;
    FPendingAskDestDir    : string;
    FWatcher              : TDirectoryWatcher;
    FIsDragging           : Boolean;
    FModalDepth           : Int32;
    FHasDeferredRefresh   : Boolean;
    FCurrentDragSources   : array of string;
    FXdndCanAccept        : Boolean;
    FCleanedUp            : Boolean;

    procedure Cleanup();
    function  GetCurrentPath(): string;
    function  GetTabCount(): Int32;
    function  GetTabPath(AIndex: Int32): string;
    function  TabTitleForPath(const APath: string): string;
    function  ResolvePlaceNodePath(ANode: TFtTreeNode; out AIsTrash: Boolean; AAllowMount: Boolean): string;
    procedure UpdateContentBars();
    procedure UpdateTrashBanner();
    procedure SaveCurrentTabState();
    procedure RestoreSelectionByPaths(const ASelected: array of string);
    procedure ReloadActiveTabPreservingState();
    procedure PollDirectoryWatches();
    procedure ClearDropHighlights();
    function  ResolveDropTarget(AX, AY: Int32; out ADestDir: string; out ADestIsTrash: Boolean; AHighlight: Boolean): Boolean;
    function  ExecuteFileTransfer(const ASources: array of string; const ADestDir: string; AAction: TFtDropAction; ADestIsTrash: Boolean): Boolean;
    procedure StartDragFromCurrentView(AX, AY: Int32);
    procedure HandleTabChange(Sender: TObject; NewIndex, OldIndex: Int32);
    procedure HandleTabClose(Sender: TObject; TabIndex: Int32; var CanClose: Boolean);
    procedure HandleWindowMouseDown(Sender: TObject; AX, AY, AButton: Int32);
    procedure HandleTableStartDrag(Sender: TObject; RowIndex, AX, AY: Int32);
    procedure HandleIconViewStartDrag(Sender: TObject; ItemIndex, AX, AY: Int32);
    function  HandleWindowDropEnter(Sender: TObject; AX, AY: Int32; const AMimeTypes: string; AActions: Int32): TFtDropAction;
    function  HandleWindowDropOver(Sender: TObject; AX, AY: Int32; AState: UInt32; APreferredAction: TFtDropAction): TFtDropAction;
    procedure HandleWindowDropLeave(Sender: TObject);
    function  HandleWindowDropData(Sender: TObject; AX, AY: Int32; AAction: TFtDropAction; AState: UInt32; const AMimeType, AData: string): Boolean;
    procedure ActionTrashRestore(Sender: TObject);
    procedure ActionEmptyTrash(Sender: TObject);
    procedure ActionPlaceOpenNewTab(Sender: TObject);
    procedure ActionPlaceEmptyTrash(Sender: TObject);
    procedure HandleDndAskMove(Sender: TObject);
    procedure HandleDndAskCopy(Sender: TObject);
    procedure HandleDndAskLink(Sender: TObject);
    procedure MenuOpenSelectionNewTab(Sender: TObject);
    procedure MenuRestoreSelection(Sender: TObject);
    procedure InitIcons();
    procedure FreeIcons();
    function  GetCachedIcon(const AIconName: string; ASize: Int32): TFtBitmap;
    procedure SetupPlacesTree();
    function  GetSelectedItem(out AItem: TFileItem): Boolean;
    function  PromptRename(const ACurrentName: string; out ANewName: string): Boolean;
    procedure ApplyViewMode(AMode: TFileSamaViewMode; APersist: Boolean);
    procedure SetViewMode(AMode: TFileSamaViewMode);
    procedure LoadSettings();
    procedure SaveSettings();
    procedure SetupUI();
    procedure HookMenu(const AId: string; AHandler: TNotifyEvent);
    procedure UpdateNavigationState();
    procedure RefreshTable();
    procedure UpdateStatusBar();
    procedure PollOpsMessages();
    procedure HandleWindowOpsTimer(Sender: TObject);
    procedure HandleThumbnailReady(const AFilePath: string; ABitmap: TFtBitmap);

    // Event handlers
    procedure HandlePathNavigate(Sender: TObject; const Path: string);

    // Menu actions
    procedure MenuNewFolder(Sender: TObject);
    procedure MenuProperties(Sender: TObject);
    procedure MenuQuit(Sender: TObject);
    procedure MenuRename(Sender: TObject);
    procedure MenuSearch(Sender: TObject);
    procedure MenuSearchRecursive(Sender: TObject);
    procedure MenuToggleHidden(Sender: TObject);
    procedure MenuRefresh(Sender: TObject);
    procedure MenuGoHome(Sender: TObject);
    procedure MenuGoDesktop(Sender: TObject);
    procedure MenuGoDocuments(Sender: TObject);
    procedure MenuGoDownloads(Sender: TObject);
    procedure MenuGoParent(Sender: TObject);
    procedure MenuGoRoot(Sender: TObject);
    procedure MenuGoLocation(Sender: TObject);
    procedure MenuOpenTerminal(Sender: TObject);
    procedure MenuAbout(Sender: TObject);
    procedure MenuOpenSelection(Sender: TObject);
  public
    constructor Create(const AInitialPath: string = ''; const AConfigPath: string = ''); reintroduce;
    procedure AfterConstruction(); override;
    procedure Close(); override;
    destructor Destroy(); override;

    procedure ApplyCliViewMode(AMode: TFileSamaViewMode);
    procedure NavigateTo(const APath: string; AAddToHistory: Boolean = True);
    function  OpenNewTab(const APath: string; AMakeActive: Boolean = True): Int32;
    procedure CloseTab(AIndex: Int32);
    procedure SwitchToTab(AIndex: Int32);
    procedure SwitchTabRelative(ADelta: Int32);
    procedure FlushWatches();
    function  PerformDropPaths(const APaths: array of string; const ADestDir: string;
                               AAction: TFtDropAction; AState: UInt32; ADestIsTrash: Boolean): Boolean;

    // Actions and Event Handlers
    procedure HandleTableSelectRow(Sender: TObject; RowIndex: Int32);
    procedure HandleTableRowDoubleClick(Sender: TObject; RowIndex: Int32);
    procedure HandleGridSelect(Sender: TObject; ItemIndex: Int32);
    procedure HandleGridActivate(Sender: TObject; ItemIndex: Int32);
    procedure HandleWindowKey(Sender: TObject; AKey: UInt32; AIsDown: Boolean);
    procedure ActionBack(Sender: TObject);
    procedure ActionForward(Sender: TObject);
    procedure ActionUp(Sender: TObject);
    procedure ActionHome(Sender: TObject);
    procedure ActionRefresh(Sender: TObject);
    procedure ActionNewFolder(Sender: TObject);
    procedure ActionToggleHidden(Sender: TObject; AToggled: Boolean);
    procedure ActionToggleViewMode(Sender: TObject);
    procedure ActionViewList(Sender: TObject);
    procedure ActionViewGrid(Sender: TObject);
    procedure UpdateViewModeButton();
    procedure HandleSearchChange(Sender: TObject; const AText: string);
    procedure HandleTreeSelect(Sender: TObject; Node: TFtTreeNode);
    procedure HandleColumnClick(Sender: TObject; ColumnIndex: Int32);
    procedure UpdateTableSortIndicators();
    function  GetSelectedItems(out AItems: TFileItemArray): Boolean;
    procedure MenuSelectAll(Sender: TObject);
    procedure MenuCopy(Sender: TObject);
    procedure MenuCut(Sender: TObject);
    procedure MenuPaste(Sender: TObject);
    procedure MenuDelete(Sender: TObject);
    procedure MenuDeletePermanent(Sender: TObject);
    procedure MenuAutoFitColumns(Sender: TObject);
    procedure MenuResetColumns(Sender: TObject);

    function  GetFileIcon(AIsDirectory: Boolean; const AFileName: string; AGrid: Boolean = False): TFtBitmap;
    function  GetFileIconName(AIsDirectory: Boolean; const AFileName: string): string;

    property Model: TDirectoryModel read FModel;
    property CurrentPath: string read GetCurrentPath;
    property ViewMode: TFileSamaViewMode read FViewMode write SetViewMode;
    property BtnViewMode: TFtButton read FBtnViewMode;
    property PathBar: TFtPathBar read FPathBar;
    property FileTable: TFtTable read FFileTable;
    property FileGrid: TFtIconView read FFileGrid;
    property PlacesTree: TFtTreeView read FPlacesTree;
    property TabNotebook: TFtNotebook read FTabNotebook;
    property TrashBanner: TFtContainer read FTrashBanner;
    property Watcher: TDirectoryWatcher read FWatcher;
    property TabCount: Int32 read GetTabCount;
    property ActiveTabIndex: Int32 read FActiveTabIndex;
    property TabPaths[AIndex: Int32]: string read GetTabPath;
    property SearchEntry: TFtTextInput read FSearchEntry;
    property StatusText: TFtLabel read FStatusText;
    property StatusRight: TFtLabel read FStatusRight;
    property History: TStringList read FHistory;
    property HistoryIndex: Int32 read FHistoryIndex;
  end;

implementation

const
  DEFAULT_COL_WIDTHS: array[0..3] of Float64 = (320.0, 90.0, 140.0, 90.0);
  MIN_COL_WIDTHS: array[0..3] of Float64 = (140.0, 70.0, 110.0, 80.0);

procedure CopyStringList(ASrc, ADst: TStringList);
var
  i: Int32;
begin
  if (ADst = nil) then Exit;
  ADst.Clear();
  if ASrc = nil then Exit;
  for i := 0 to ASrc.Count - 1 do
    ADst.Add(ASrc[i]);
end;

function CleanSlashes(const APath: string): string;
begin
  Result := APath;
  while (Length(Result) > 1) and (Result[Length(Result) - 1] = Ord('/')) do
    SetLength(Result, Length(Result) - 1);
end;

function GetDefaultConfigPath(): string;
var
  homeDir: string;
begin
  homeDir := GetEnvironmentVariable('HOME');
  if homeDir = '' then
    Result := ''
  else
    Result := IncludeTrailingPathDelimiter(homeDir) + '.config/kirana/filesama.ini';
end;

procedure TFileSamaWindow.HandleWindowOpsTimer(Sender: TObject);
begin
  GetSharedThumbnailService().PollDeliveries();
  PollOpsMessages();
  PollDirectoryWatches();
end;

{ TFileTabState }

constructor TFileTabState.Create(const APath: string);
begin
  inherited Create();
  CurrentPath := APath;
  History := TStringList.Create();
  HistoryIndex := -1;
  SortColumn := 0;
  SortAscending := True;
  FilterQuery := '';
  SearchRecursive := False;
  ListScrollX := 0.0;
  ListScrollY := 0.0;
  GridScrollX := 0.0;
  GridScrollY := 0.0;
  SetLength(SelectedPaths, 0);
  NeedsRefresh := False;
end;

destructor TFileTabState.Destroy();
begin
  if History <> nil then
  begin
    History.Free();
    History := nil;
  end;
  SetLength(SelectedPaths, 0);
  inherited Destroy();
end;

// -----------------------------------------------------------------------------
// TFileSamaWindow Implementation
// -----------------------------------------------------------------------------

constructor TFileSamaWindow.Create(const AInitialPath: string; const AConfigPath: string);
begin
  ApplyFileSamaStyles();
  inherited Create(1040, 680, 'filesama', 'TFileSamaWindow');

  FInitialPathArg := AInitialPath;
  FModel := TDirectoryModel.Create();
  FHistory := TStringList.Create();
  FHistoryIndex := -1;
  FFilterQuery := '';
  FSearchRecursive := False;
  FNavigating := False;
  FPersistedViewMode := fsvmList;
  FTabs := TList<TFileTabState>.Create();
  FPlacePaths := TList<string>.Create();
  FActiveTabIndex := -1;
  FTabSwitching := False;
  FLastTabStripShown := False;
  FLastTrashBannerShown := False;
  FWatcher := TDirectoryWatcher.Create();
  FIsDragging := False;
  FModalDepth := 0;
  FHasDeferredRefresh := False;
  FXdndCanAccept := False;
  FCleanedUp := False;
  SetLength(FCurrentDragSources, 0);
  SetLength(FPendingAskSources, 0);
  if AConfigPath <> '' then
    FConfigPath := AConfigPath
  else
    FConfigPath := GetDefaultConfigPath();

  FOpsClient := TFileOpsIpcClient.Create();
  FOpsClient.Connect();
end;

procedure TFileSamaWindow.AfterConstruction();
var
  startPath: string;
begin
  inherited AfterConstruction();

  FtApp().SetTimer(30, @HandleWindowOpsTimer);

  InitIcons();
  SetupUI();
  LoadSettings();

  GetSharedThumbnailService().RegisterListener(@HandleThumbnailReady);

  if FInitialPathArg <> '' then
    startPath := FInitialPathArg
  else
    startPath := GetHomeDir();

  OpenNewTab(startPath, True);
end;

procedure TFileSamaWindow.Cleanup();
begin
  if FCleanedUp then Exit;
  FCleanedUp := True;
  SaveSettings();
  FtApp().ClearTimer();
  GetSharedThumbnailService().UnregisterListener(@HandleThumbnailReady);
  if FWatcher <> nil then
  begin
    FWatcher.Free();
    FWatcher := nil;
  end;
  if FOpsClient <> nil then
  begin
    FOpsClient.Free();
    FOpsClient := nil;
  end;
end;

procedure TFileSamaWindow.Close();
begin
  Cleanup();
  inherited Close();
end;

destructor TFileSamaWindow.Destroy();
begin
  Cleanup();
  if FTabs <> nil then
  begin
    FTabs.Clear();
    FTabs.Free();
    FTabs := nil;
  end;
  if FPlacePaths <> nil then
  begin
    FPlacePaths.Clear();
    FPlacePaths.Free();
    FPlacePaths := nil;
  end;
  if FPlacesTree <> nil then
    FPlacesTree.Clear();
  FreeIcons();
  if FHistory <> nil then
  begin
    FHistory.Free();
    FHistory := nil;
  end;
  if FModel <> nil then
  begin
    FModel.Free();
    FModel := nil;
  end;
  inherited Destroy();
end;

procedure TFileSamaWindow.InitIcons();
var
  k: TFileSamaPlaceIconKind;
  names: array[TFileSamaPlaceIconKind] of string;
begin
  names[TFileSamaPlaceIconKind.pikHome] := 'outline-home';
  names[TFileSamaPlaceIconKind.pikDesktop] := 'outline-desktop';
  names[TFileSamaPlaceIconKind.pikDocuments] := 'outline-documents';
  names[TFileSamaPlaceIconKind.pikDownloads] := 'outline-downloads';
  names[TFileSamaPlaceIconKind.pikPictures] := 'outline-pictures';
  names[TFileSamaPlaceIconKind.pikMusic] := 'outline-music';
  names[TFileSamaPlaceIconKind.pikDrive] := 'outline-drive';
  names[TFileSamaPlaceIconKind.pikTrash] := 'outline-trash';
  names[TFileSamaPlaceIconKind.pikVideos] := 'outline-videos';
  names[TFileSamaPlaceIconKind.pikBookmark] := 'outline-bookmark';

  if FIconCache = nil then
    FIconCache := TDictionary<string, TFtBitmap>.Create();

  for k := Low(TFileSamaPlaceIconKind) to High(TFileSamaPlaceIconKind) do
  begin
    FPlaceIcons[k] := FtApp().GetIconBitmap(names[k], 16, 16, False);
    FPlaceIconsDark[k] := FtApp().GetIconBitmap(names[k], 16, 16, True);
    FPlaceIconsSelected[k] := FtApp().GetIconBitmap(names[k] + '-white', 16, 16, False);
  end;
end;

procedure TFileSamaWindow.FreeIcons();
var
  k: TFileSamaPlaceIconKind;
begin
  if FIconCache <> nil then
  begin
    FIconCache.Clear();
    FIconCache.Free();
    FIconCache := nil;
  end;

  for k := Low(TFileSamaPlaceIconKind) to High(TFileSamaPlaceIconKind) do
  begin
    FPlaceIcons[k] := nil;
    FPlaceIconsDark[k] := nil;
    FPlaceIconsSelected[k] := nil;
  end;
end;

function TFileSamaWindow.GetCachedIcon(const AIconName: string; ASize: Int32): TFtBitmap;
var
  key: string;
  bmp: TFtBitmap;
begin
  if FIconCache = nil then
    FIconCache := TDictionary<string, TFtBitmap>.Create();

  key := Format('%s@%d', [AIconName, ASize]);
  if FIconCache.TryGetValue(key, bmp) then
    Exit(bmp);

  bmp := FtApp().GetIconBitmap(AIconName, ASize, ASize, FtApp().DarkMode);
  if bmp = nil then
    bmp := FtApp().GetIconBitmap('file', ASize, ASize, FtApp().DarkMode);

  FIconCache.Add(key, bmp);
  Result := bmp;
end;

function TFileSamaWindow.GetFileIcon(AIsDirectory: Boolean; const AFileName: string; AGrid: Boolean = False): TFtBitmap;
var
  sz: Int32;
  iconName: string;
begin
  if AGrid then sz := 48 else sz := 16;
  iconName := GetFileIconName(AIsDirectory, AFileName);
  Result := GetCachedIcon(iconName, sz);
end;

function TFileSamaWindow.GetFileIconName(AIsDirectory: Boolean; const AFileName: string): string;
begin
  if FModel <> nil then
    Result := FModel.GetIconName(AFileName, AIsDirectory)
  else
    Result := GetFileItemIconName(AFileName, AIsDirectory);
end;

procedure TFileSamaWindow.SetupPlacesTree();
var
  homeDir, bkmkFile, bkmkText, line, uri, bLabel, bPath, devTitle, devTarget: string;
  spacePos, i: Int32;
  bkmkLines: TList<string>;
  compNode, devNode: TFtTreeNode;
  devices: TStorageDeviceArray;
  devItem: TStorageDevice;

  procedure AddPlaceNode(AParent: TFtTreeNode; const AText, APath: string; AKind: TFileSamaPlaceIconKind);
  var
    n: TFtTreeNode;
  begin
    if (APath <> homeDir) and (APath <> '/') and not DirectoryExists(APath) and not StartsStr('/dev/', APath) then
      Exit;
    n := FPlacesTree.AddNode(AText, AParent);
    n.Expanded := True;
    n.SetIcon(FPlaceIcons[AKind]);
    n.IconDark := FPlaceIconsDark[AKind];
    n.IconSelected := FPlaceIconsSelected[AKind];
    n.Tag := FPlacePaths.Count;
    FPlacePaths.Add(APath);
  end;

begin
  if FPlacesTree = nil then Exit;
  if FPlacePaths <> nil then
    FPlacePaths.Clear();
  FPlacesTree.Clear();

  homeDir := GetHomeDir();

  { Section 1: Computer }
  compNode := FPlacesTree.AddNode('Computer');
  compNode.IsHeader := True;
  compNode.Expanded := True;
  compNode.Tag := -1;

  AddPlaceNode(compNode, 'Home',      homeDir, TFileSamaPlaceIconKind.pikHome);
  AddPlaceNode(compNode, 'Desktop',   GetDesktopDir(), TFileSamaPlaceIconKind.pikDesktop);
  AddPlaceNode(compNode, 'Documents', GetDocumentsDir(), TFileSamaPlaceIconKind.pikDocuments);
  AddPlaceNode(compNode, 'Downloads', GetDownloadsDir(), TFileSamaPlaceIconKind.pikDownloads);
  AddPlaceNode(compNode, 'Pictures',  GetPicturesDir(), TFileSamaPlaceIconKind.pikPictures);
  AddPlaceNode(compNode, 'Music',     GetMusicDir(), TFileSamaPlaceIconKind.pikMusic);
  AddPlaceNode(compNode, 'Videos',    GetVideosDir(), TFileSamaPlaceIconKind.pikVideos);
  AddPlaceNode(compNode, 'Root',      '/', TFileSamaPlaceIconKind.pikDrive);
  AddPlaceNode(compNode, 'Trash',     GetTrashFilesDir(), TFileSamaPlaceIconKind.pikTrash);

  { Bookmarks from ~/.config/gtk-3.0/bookmarks }
  bkmkFile := homeDir + '/.config/gtk-3.0/bookmarks';
  if FileExists(bkmkFile) then
  begin
    bkmkText := FtReadTextFile(bkmkFile);
    if bkmkText <> '' then
    begin
      bkmkLines := SplitLines(bkmkText);
      try
        for i := 0 to bkmkLines.Count - 1 do
        begin
          line := Trim(bkmkLines[i]);
          if (line = '') or (line[0] = Ord('#')) then Continue;
          if StartsStr('file://', line) then
          begin
            spacePos := Pos(' ', line);
            if spacePos >= 0 then
            begin
              uri := Copy(line, 0, spacePos);
              bLabel := Trim(Copy(line, spacePos + 1, Length(line) - spacePos - 1));
            end
            else
            begin
              uri := line;
              bLabel := '';
            end;
            bPath := UriToPath(uri);
            if bLabel = '' then
              bLabel := ExtractFileName(bPath);
            if bLabel = '' then
              bLabel := bPath;
            if (bPath <> homeDir) and
               (bPath <> GetDesktopDir()) and
               (bPath <> GetDocumentsDir()) and
               (bPath <> GetDownloadsDir()) and
               (bPath <> GetPicturesDir()) and
               (bPath <> GetMusicDir()) and
               (bPath <> GetVideosDir()) and
               DirectoryExists(bPath) then
              AddPlaceNode(compNode, bLabel, bPath, TFileSamaPlaceIconKind.pikBookmark);
          end;
        end;
      finally
        bkmkLines.Free();
      end;
    end;
  end;

  { Section 2: Devices }
  devNode := FPlacesTree.AddNode('Devices');
  devNode.IsHeader := True;
  devNode.Expanded := True;
  devNode.Tag := -1;

  devices := GetStorageDevices();
  for i := 0 to High(devices) do
  begin
    devItem := devices[i];

    if devItem.VolumeLabel <> '' then
      devTitle := devItem.VolumeLabel
    else if devItem.IsRemovable then
    begin
      if devItem.Model <> '' then
        devTitle := devItem.Model + ' (' + devItem.SizeStr + ')'
      else
        devTitle := 'USB Drive (' + devItem.SizeStr + ')';
    end
    else
    begin
      if devItem.SizeStr <> '' then
        devTitle := devItem.Name + ' (' + devItem.SizeStr + ')'
      else
        devTitle := devItem.Name;
    end;

    if devItem.MountPoint <> '' then
      devTarget := devItem.MountPoint
    else
      devTarget := devItem.DevPath;

    AddPlaceNode(devNode, devTitle, devTarget, TFileSamaPlaceIconKind.pikDrive);
  end;
end;

function TFileSamaWindow.GetCurrentPath(): string;
begin
  if FModel <> nil then
    Result := FModel.CurrentPath
  else
    Result := '';
end;

procedure TFileSamaWindow.SetupUI();
var
  w: TFtWidget;
  i: Int32;
begin
  w := FindWidget('tabNotebook');
  if w is TFtNotebook then
  begin
    FTabNotebook := TFtNotebook(w);
    FTabNotebook.OnTabChange := @HandleTabChange;
    FTabNotebook.OnTabClose := @HandleTabClose;
  end;

  w := FindWidget('trashBanner');
  if w is TFtContainer then FTrashBanner := TFtContainer(w);

  w := FindWidget('trashBannerLabel');
  if w is TFtLabel then FTrashBannerLabel := TFtLabel(w);

  w := FindWidget('btnTrashRestore');
  if w is TFtButton then
  begin
    FBtnTrashRestore := TFtButton(w);
    FBtnTrashRestore.OnClick := @ActionTrashRestore;
  end;

  w := FindWidget('btnTrashEmpty');
  if w is TFtButton then
  begin
    FBtnTrashEmpty := TFtButton(w);
    FBtnTrashEmpty.OnClick := @ActionEmptyTrash;
  end;

  w := FindWidget('pathBar');
  if w is TFtPathBar then FPathBar := TFtPathBar(w);

  w := FindWidget('fileTable');
  if w is TFtTable then FFileTable := TFtTable(w);

  w := FindWidget('placesTree');
  if w is TFtTreeView then FPlacesTree := TFtTreeView(w);

  w := FindWidget('searchEntry');
  if w is TFtTextInput then FSearchEntry := TFtTextInput(w);

  w := FindWidget('statusText');
  if w is TFtLabel then FStatusText := TFtLabel(w);

  w := FindWidget('statusRight');
  if w is TFtLabel then FStatusRight := TFtLabel(w);

  w := FindWidget('btnBack');
  if w is TFtButton then FBtnBack := TFtButton(w);

  w := FindWidget('btnForward');
  if w is TFtButton then FBtnForward := TFtButton(w);

  w := FindWidget('btnUp');
  if w is TFtButton then FBtnUp := TFtButton(w);

  w := FindWidget('btnHome');
  if w is TFtButton then FBtnHome := TFtButton(w);

  w := FindWidget('btnNewFolder');
  if w is TFtButton then FBtnNewFolder := TFtButton(w);

  w := FindWidget('btnViewMode');
  if w is TFtButton then
  begin
    FBtnViewMode := TFtButton(w);
    FBtnViewMode.OnClick := @ActionToggleViewMode;
    UpdateViewModeButton();
  end;

  w := FindWidget('fileContextMenu');
  if w is TFtContextMenu then FFileContextMenu := TFtContextMenu(w);

  w := FindWidget('fileGrid');
  if w is TFtIconView then
  begin
    FFileGrid := TFtIconView(w);
    FFileGrid.ScrollBarMode := ftsbmVerticalOnly;
    FFileGrid.MultiSelect := True;
    FFileGrid.OnSelect := @HandleGridSelect;
    FFileGrid.OnActivate := @HandleGridActivate;
    FFileGrid.OnStartDrag := @HandleIconViewStartDrag;
    if FFileContextMenu <> nil then
      FFileGrid.ContextMenu := FFileContextMenu;
  end;

  if FBtnBack <> nil then FBtnBack.OnClick := @ActionBack;
  if FBtnForward <> nil then FBtnForward.OnClick := @ActionForward;
  if FBtnUp <> nil then FBtnUp.OnClick := @ActionUp;
  if FBtnHome <> nil then FBtnHome.OnClick := @ActionHome;
  if FBtnNewFolder <> nil then FBtnNewFolder.OnClick := @ActionNewFolder;

  if FPathBar <> nil then FPathBar.OnNavigate := @HandlePathNavigate;
  if FPlacesTree <> nil then FPlacesTree.OnSelect := @HandleTreeSelect;
  if FSearchEntry <> nil then FSearchEntry.OnChange := @HandleSearchChange;

  if FFileTable <> nil then
  begin
    FFileTable.MultiSelect := True;
    FFileTable.AllowColumnResize := True;
    for i := 0 to 3 do
    begin
      if i < FFileTable.ColumnCount then
        FFileTable.Columns[i].MinWidth := MIN_COL_WIDTHS[i];
    end;
    FFileTable.OnSelect := @HandleTableSelectRow;
    FFileTable.OnActivate := @HandleTableRowDoubleClick;
    FFileTable.OnColumnClick := @HandleColumnClick;
    FFileTable.OnStartDrag := @HandleTableStartDrag;
    if FFileContextMenu <> nil then
      FFileTable.ContextMenu := FFileContextMenu;
    UpdateTableSortIndicators();
  end;

  HookMenu('newFolderItem', @MenuNewFolder);
  HookMenu('propertiesItem', @MenuProperties);
  HookMenu('quitItem', @MenuQuit);
  HookMenu('cutItem', @MenuCut);
  HookMenu('copyItem', @MenuCopy);
  HookMenu('pasteItem', @MenuPaste);
  HookMenu('renameItem', @MenuRename);
  HookMenu('deleteItem', @MenuDelete);
  HookMenu('deletePermanentItem', @MenuDeletePermanent);
  HookMenu('selectAllItem', @MenuSelectAll);
  HookMenu('refreshItem', @MenuRefresh);
  HookMenu('showHiddenItem', @MenuToggleHidden);
  HookMenu('autoFitColumnsItem', @MenuAutoFitColumns);
  HookMenu('resetColumnsItem', @MenuResetColumns);
  HookMenu('goHomeItem', @MenuGoHome);
  HookMenu('goDesktopItem', @MenuGoDesktop);
  HookMenu('goDocumentsItem', @MenuGoDocuments);
  HookMenu('goDownloadsItem', @MenuGoDownloads);
  HookMenu('goParentItem', @MenuGoParent);
  HookMenu('goRootItem', @MenuGoRoot);
  HookMenu('goLocationItem', @MenuGoLocation);
  HookMenu('openTerminalItem', @MenuOpenTerminal);
  HookMenu('aboutItem', @MenuAbout);

  HookMenu('searchItem', @MenuSearch);
  HookMenu('searchRecursiveItem', @MenuSearchRecursive);

  HookMenu('ctxOpenItem', @MenuOpenSelection);
  HookMenu('ctxOpenNewTabItem', @MenuOpenSelectionNewTab);
  HookMenu('ctxRestoreItem', @MenuRestoreSelection);
  HookMenu('ctxOpenTerminalItem', @MenuOpenTerminal);
  HookMenu('ctxCutItem', @MenuCut);
  HookMenu('ctxCopyItem', @MenuCopy);
  HookMenu('ctxPasteItem', @MenuPaste);
  HookMenu('ctxRenameItem', @MenuRename);
  HookMenu('ctxDeleteItem', @MenuDelete);
  HookMenu('ctxDeletePermanentItem', @MenuDeletePermanent);
  HookMenu('ctxPropertiesItem', @MenuProperties);

  FPlacesContextMenu := TFtContextMenu.Create(Self);
  FDndAskMenu := TFtContextMenu.Create(Self);

  Self.OnKey := @HandleWindowKey;
  Self.OnMouseDown := @HandleWindowMouseDown;
  Self.OnDropEnter := @HandleWindowDropEnter;
  Self.OnDropOver := @HandleWindowDropOver;
  Self.OnDropLeave := @HandleWindowDropLeave;
  Self.OnDropData := @HandleWindowDropData;

  SetupPlacesTree();

  if FViewMode = fsvmList then
  begin
    if FFileTable <> nil then FFileTable.SetFocus();
  end
  else
  begin
    if FFileGrid <> nil then FFileGrid.SetFocus();
  end;
end;

procedure TFileSamaWindow.HookMenu(const AId: string; AHandler: TNotifyEvent);
var
  mi: TFtMenuItem;
begin
  mi := FindMenuItem(AId);
  if mi <> nil then
    mi.OnClick := AHandler;
end;

procedure TFileSamaWindow.NavigateTo(const APath: string; AAddToHistory: Boolean);
var
  resolved, oldTabPath: string;
  activeTab: TFileTabState;
  page: TFtTabPage;
begin
  if FNavigating then Exit;
  FNavigating := True;
  try
    resolved := CleanSlashes(ExpandFileName(APath));
    if not DirectoryExists(resolved) then Exit;

    if AAddToHistory then
    begin
      while FHistory.Count > FHistoryIndex + 1 do
        FHistory.Delete(FHistory.Count - 1);
      FHistory.Add(resolved);
      FHistoryIndex := FHistory.Count - 1;
    end;

    GetSharedThumbnailService().CancelPending();
    FModel.ScanDirectory(resolved);

    if (FTabs <> nil) and (FActiveTabIndex >= 0) and (FActiveTabIndex < FTabs.Count) then
    begin
      activeTab := FTabs[FActiveTabIndex];
      oldTabPath := activeTab.CurrentPath;
      if oldTabPath <> resolved then
      begin
        if (FWatcher <> nil) and (oldTabPath <> '') then
          FWatcher.RemoveWatch(oldTabPath);
        if FWatcher <> nil then
          FWatcher.AddWatch(resolved);
        activeTab.CurrentPath := resolved;
      end;
      activeTab.NeedsRefresh := False;
      CopyStringList(FHistory, activeTab.History);
      activeTab.HistoryIndex := FHistoryIndex;
      if (FTabNotebook <> nil) and (FActiveTabIndex < FTabNotebook.PageCount) then
      begin
        page := FTabNotebook.GetPage(FActiveTabIndex);
        if page <> nil then
          page.Title := TabTitleForPath(resolved);
      end;
    end;

    if FPathBar <> nil then
      FPathBar.Path := resolved;

    Title := ExtractFileName(resolved) + ' — Files';
    if Title = ' — Files' then
      Title := '/ — Files';

    RefreshTable();
    UpdateNavigationState();
    UpdateStatusBar();
    UpdateTrashBanner();
    if FViewMode = fsvmList then
    begin
      if FFileTable <> nil then FFileTable.SetFocus();
    end
    else
    begin
      if FFileGrid <> nil then FFileGrid.SetFocus();
    end;
  finally
    FNavigating := False;
  end;
end;

procedure TFileSamaWindow.RefreshTable();
var
  i, rowIdx, gridIdx: Int32;
  item: TFileItem;
  matches: Boolean;
  thumbBmp: TFtBitmap;
  emptyCells: array of string;
begin
  if (FFileTable = nil) and (FFileGrid = nil) then Exit;

  UpdateTableSortIndicators();

  if FFileTable <> nil then FFileTable.Clear();
  if FFileGrid <> nil then FFileGrid.Clear();
  SetLength(FFilteredIndices, 0);
  SetLength(emptyCells, 0);

  for i := 0 to FModel.Count - 1 do
  begin
    item := FModel[i];

    if (FFilterQuery <> '') and (not FSearchRecursive) and (FFilterQuery[0] <> Ord('*')) then
    begin
      matches := Pos(LowerCase(FFilterQuery), LowerCase(item.Name)) >= 0;
      if not matches then Continue;
    end;

    SetLength(FFilteredIndices, Length(FFilteredIndices) + 1);
    FFilteredIndices[High(FFilteredIndices)] := i;

    if FFileTable <> nil then
    begin
      rowIdx := FFileTable.AddRow(emptyCells);
      FFileTable.SetCell(rowIdx, 0, item.Name);
      FFileTable.SetCell(rowIdx, 1, item.SizeFormatted);
      FFileTable.SetCell(rowIdx, 2, item.ModTimeFormatted);
      FFileTable.SetCell(rowIdx, 3, item.TypeDescription);
      FFileTable.SetCellIcon(rowIdx, 0, GetFileIcon(item.IsDirectory, item.Name, False));
    end;

    if FFileGrid <> nil then
    begin
      thumbBmp := nil;
      if not item.IsDirectory then
        thumbBmp := GetSharedThumbnailService().GetCachedBitmap(item.FullPath, 48, item.MTime);

      if thumbBmp <> nil then
        gridIdx := FFileGrid.AddItem(item.Name, thumbBmp)
      else
      begin
        gridIdx := FFileGrid.AddItem(item.Name, GetFileIcon(item.IsDirectory, item.Name, True));
        if not item.IsDirectory and (FViewMode = fsvmGrid) then
          GetSharedThumbnailService().Enqueue(item.FullPath, item.MTime, 48, FtApp().DarkMode);
      end;
      FFileGrid.Items[gridIdx].IconName := GetFileIconName(item.IsDirectory, item.Name);
      FFileGrid.Items[gridIdx].Tag := i;
    end;
  end;
end;

procedure TFileSamaWindow.HandleThumbnailReady(const AFilePath: string; ABitmap: TFtBitmap);
var
  i, modelIdx: Int32;
begin
  if (FFileGrid = nil) or (ABitmap = nil) then Exit;

  for i := 0 to Length(FFilteredIndices) - 1 do
  begin
    modelIdx := FFilteredIndices[i];
    if (modelIdx >= 0) and (modelIdx < FModel.Count) then
    begin
      if FModel.Items[modelIdx].FullPath = AFilePath then
      begin
        if (i >= 0) and (i < FFileGrid.ItemCount) then
          FFileGrid.Items[i].Icon := ABitmap;
        Break;
      end;
    end;
  end;
end;

procedure TFileSamaWindow.UpdateNavigationState();
begin
  if FBtnBack <> nil then
    FBtnBack.Enabled := (FHistoryIndex > 0);

  if FBtnForward <> nil then
    FBtnForward.Enabled := (FHistoryIndex < FHistory.Count - 1);

  if FBtnUp <> nil then
    FBtnUp.Enabled := (FModel.CurrentPath <> '/') and (FModel.CurrentPath <> '');
end;

procedure TFileSamaWindow.UpdateStatusBar();
var
  dirs, files, i: Int32;
  infoStr: string;
begin
  dirs := 0;
  files := 0;
  for i := 0 to FModel.Count - 1 do
  begin
    if FModel[i].IsDirectory then
      Inc(dirs)
    else
      Inc(files);
  end;

  infoStr := Format('%d items (%d folders, %d files)', [FModel.Count, dirs, files]);
  if FStatusText <> nil then
    FStatusText.Text := infoStr;

  if FStatusRight <> nil then
    FStatusRight.Text := GetAvailableDiskSpace(FModel.CurrentPath);
end;

procedure TFileSamaWindow.HandlePathNavigate(Sender: TObject; const Path: string);
begin
  NavigateTo(Path, True);
end;

procedure TFileSamaWindow.HandleTreeSelect(Sender: TObject; Node: TFtTreeNode);
var
  targetPath: string;
  isTrash: Boolean;
begin
  targetPath := ResolvePlaceNodePath(Node, isTrash, True);
  if targetPath <> '' then
    NavigateTo(targetPath, True);
end;

function TFileSamaWindow.GetSelectedItem(out AItem: TFileItem): Boolean;
var
  selIdx, modelIdx: Int32;
begin
  AItem := nil;
  Result := False;
  if FViewMode = fsvmList then
  begin
    if FFileTable <> nil then
      selIdx := FFileTable.SelectedRow
    else
      selIdx := -1;
  end
  else
  begin
    if FFileGrid <> nil then
      selIdx := FFileGrid.SelectedIndex
    else
      selIdx := -1;
  end;

  if (selIdx >= 0) and (selIdx < Length(FFilteredIndices)) then
  begin
    modelIdx := FFilteredIndices[selIdx];
    if (modelIdx >= 0) and (modelIdx < FModel.Count) then
    begin
      AItem := FModel[modelIdx];
      Result := True;
    end;
  end;
end;

function TFileSamaWindow.GetSelectedItems(out AItems: TFileItemArray): Boolean;
var
  indices: array of Int32;
  i, selIdx, modelIdx: Int32;
  item: TFileItem;
begin
  SetLength(AItems, 0);
  SetLength(indices, 0);

  if FViewMode = fsvmList then
  begin
    if FFileTable <> nil then
    begin
      indices := FFileTable.GetSelectedRows();
      if (Length(indices) = 0) and (FFileTable.SelectedRow >= 0) then
      begin
        SetLength(indices, 1);
        indices[0] := FFileTable.SelectedRow;
      end;
    end;
  end
  else
  begin
    if FFileGrid <> nil then
    begin
      indices := FFileGrid.GetSelectedIndices();
      if (Length(indices) = 0) and (FFileGrid.SelectedIndex >= 0) then
      begin
        SetLength(indices, 1);
        indices[0] := FFileGrid.SelectedIndex;
      end;
    end;
  end;

  for i := 0 to Length(indices) - 1 do
  begin
    selIdx := indices[i];
    if (selIdx >= 0) and (selIdx < Length(FFilteredIndices)) then
    begin
      modelIdx := FFilteredIndices[selIdx];
      if (modelIdx >= 0) and (modelIdx < FModel.Count) then
      begin
        SetLength(AItems, Length(AItems) + 1);
        AItems[High(AItems)] := FModel[modelIdx];
      end;
    end;
  end;

  if (Length(AItems) = 0) and GetSelectedItem(item) then
  begin
    SetLength(AItems, 1);
    AItems[0] := item;
  end;

  Result := Length(AItems) > 0;
end;

procedure TFileSamaWindow.ApplyViewMode(AMode: TFileSamaViewMode; APersist: Boolean);
var
  selIdx, itemIdx, i: Int32;
begin
  FViewMode := AMode;
  if APersist then
    FPersistedViewMode := AMode;
  UpdateViewModeButton();

  if (FFileTable <> nil) and (FFileGrid <> nil) then
  begin
    if FViewMode = fsvmList then
    begin
      selIdx := FFileGrid.SelectedIndex;
      FFileGrid.Visible := False;
      FFileTable.Visible := True;
      FFileTable.SetFocus();
      if selIdx >= 0 then
      begin
        FFileTable.SelectedRow := selIdx;
        HandleTableSelectRow(FFileTable, selIdx);
      end
      else
        UpdateStatusBar();
    end
    else
    begin
      selIdx := FFileTable.SelectedRow;
      FFileTable.Visible := False;
      FFileGrid.Visible := True;
      FFileGrid.SetFocus();

      for i := 0 to Length(FFilteredIndices) - 1 do
      begin
        itemIdx := FFilteredIndices[i];
        if (itemIdx >= 0) and (itemIdx < FModel.Count) then
        begin
          if not FModel.Items[itemIdx].IsDirectory then
            GetSharedThumbnailService().Enqueue(FModel.Items[itemIdx].FullPath, FModel.Items[itemIdx].MTime, 48, FtApp().DarkMode);
        end;
      end;
      if selIdx >= 0 then
      begin
        FFileGrid.SelectedIndex := selIdx;
        FFileGrid.ScrollIntoView(selIdx);
        HandleGridSelect(FFileGrid, selIdx);
      end
      else
        UpdateStatusBar();
    end;
  end;
end;

procedure TFileSamaWindow.SetViewMode(AMode: TFileSamaViewMode);
begin
  ApplyViewMode(AMode, True);
end;

procedure TFileSamaWindow.ApplyCliViewMode(AMode: TFileSamaViewMode);
begin
  ApplyViewMode(AMode, False);
end;

procedure TFileSamaWindow.LoadSettings();
var
  content, section, line, key, val, modeStr: string;
  lines: TList<string>;
  i, eqPos, colIdx: Int32;
  colW: Float64;
begin
  if (FConfigPath = '') or not FileExists(FConfigPath) then Exit;

  content := FtReadTextFile(FConfigPath);
  if content = '' then Exit;

  lines := SplitLines(content);
  try
    section := '';
    for i := 0 to lines.Count - 1 do
    begin
      line := Trim(lines[i]);
      if (line = '') or (line[0] = Ord('#')) or (line[0] = Ord(';')) then Continue;
      if (line[0] = Ord('[')) and (line[Length(line) - 1] = Ord(']')) then
      begin
        section := LowerCase(Trim(Copy(line, 1, Length(line) - 2)));
        Continue;
      end;
      if section <> 'view' then Continue;

      eqPos := Pos('=', line);
      if eqPos < 0 then Continue;
      key := LowerCase(Trim(Copy(line, 0, eqPos)));
      val := Trim(Copy(line, eqPos + 1, Length(line) - eqPos - 1));

      if key = 'mode' then
      begin
        modeStr := LowerCase(val);
        if modeStr = 'grid' then
          ApplyViewMode(fsvmGrid, True)
        else
          ApplyViewMode(fsvmList, True);
      end
      else if StartsStr('colwidth', key) and (FFileTable <> nil) then
      begin
        colIdx := StrToIntDef(Copy(key, 8, Length(key) - 8), -1);
        if (colIdx >= 0) and (colIdx <= 3) and (colIdx < FFileTable.ColumnCount) then
        begin
          if not TryStrToFloat(val, colW) then
            colW := DEFAULT_COL_WIDTHS[colIdx];
          if colW < MIN_COL_WIDTHS[colIdx] then
            colW := MIN_COL_WIDTHS[colIdx];
          FFileTable.Columns[colIdx].Width := colW;
        end;
      end;
    end;
  finally
    lines.Free();
  end;
end;

procedure TFileSamaWindow.SaveSettings();
var
  cfgDir, modeStr, textOut: string;
  i: Int32;
begin
  if FConfigPath = '' then Exit;

  cfgDir := ExtractFileDir(FConfigPath);
  if (cfgDir <> '') and not DirectoryExists(cfgDir) then
    ForceDirectories(cfgDir);

  if FPersistedViewMode = fsvmGrid then
    modeStr := 'grid'
  else
    modeStr := 'list';

  textOut := '[View]' + LineEnding +
             'Mode=' + modeStr + LineEnding;

  if FFileTable <> nil then
  begin
    for i := 0 to 3 do
    begin
      if i < FFileTable.ColumnCount then
        textOut := textOut + 'ColWidth' + IntToStr(i) + '=' + FloatToStr(FFileTable.Columns[i].Width) + LineEnding;
    end;
  end;

  FtWriteTextFile(FConfigPath, textOut);
end;

procedure TFileSamaWindow.HandleTableSelectRow(Sender: TObject; RowIndex: Int32);
var
  modelIdx, selCount, selRow: Int32;
  item: TFileItem;
  indices: array of Int32;
begin
  if FFileTable <> nil then
  begin
    selCount := FFileTable.GetSelectedRowCount();
    if selCount = 0 then
    begin
      UpdateStatusBar();
      Exit;
    end;
    if selCount > 1 then
    begin
      if FStatusText <> nil then
        FStatusText.Text := Format('%d items selected', [selCount]);
      Exit;
    end;

    indices := FFileTable.GetSelectedRows();
    if Length(indices) = 1 then
      selRow := indices[0]
    else
      selRow := RowIndex;
  end
  else
    selRow := RowIndex;

  if (selRow >= 0) and (selRow < Length(FFilteredIndices)) then
  begin
    modelIdx := FFilteredIndices[selRow];
    if (modelIdx >= 0) and (modelIdx < FModel.Count) then
    begin
      item := FModel[modelIdx];
      if FStatusText <> nil then
        FStatusText.Text := Format('"%s" selected (%s, %s)', [item.Name, item.TypeDescription, item.SizeFormatted]);
      UpdateTrashBanner();
      Exit;
    end;
  end;

  UpdateStatusBar();
  UpdateTrashBanner();
end;

procedure TFileSamaWindow.HandleTableRowDoubleClick(Sender: TObject; RowIndex: Int32);
var
  modelIdx: Int32;
  item: TFileItem;
begin
  if (RowIndex >= 0) and (RowIndex < Length(FFilteredIndices)) then
  begin
    modelIdx := FFilteredIndices[RowIndex];
    if (modelIdx >= 0) and (modelIdx < FModel.Count) then
    begin
      item := FModel[modelIdx];
      if item.IsDirectory then
        NavigateTo(item.FullPath, True)
      else
        LaunchFile(item.FullPath);
    end;
  end;
end;

procedure TFileSamaWindow.HandleGridSelect(Sender: TObject; ItemIndex: Int32);
var
  modelIdx, selCount, selIdx: Int32;
  item: TFileItem;
  indices: array of Int32;
begin
  if FFileGrid <> nil then
  begin
    selCount := FFileGrid.GetSelectedCount();
    if selCount = 0 then
    begin
      UpdateStatusBar();
      Exit;
    end;
    if selCount > 1 then
    begin
      if FStatusText <> nil then
        FStatusText.Text := Format('%d items selected', [selCount]);
      Exit;
    end;

    indices := FFileGrid.GetSelectedIndices();
    if Length(indices) = 1 then
      selIdx := indices[0]
    else
      selIdx := ItemIndex;
  end
  else
    selIdx := ItemIndex;

  if (selIdx >= 0) and (selIdx < Length(FFilteredIndices)) then
  begin
    modelIdx := FFilteredIndices[selIdx];
    if (modelIdx >= 0) and (modelIdx < FModel.Count) then
    begin
      item := FModel[modelIdx];
      if FStatusText <> nil then
        FStatusText.Text := Format('"%s" selected (%s, %s)', [item.Name, item.TypeDescription, item.SizeFormatted]);
      UpdateTrashBanner();
      Exit;
    end;
  end;

  UpdateStatusBar();
  UpdateTrashBanner();
end;

procedure TFileSamaWindow.HandleGridActivate(Sender: TObject; ItemIndex: Int32);
var
  modelIdx: Int32;
  item: TFileItem;
begin
  if (ItemIndex >= 0) and (ItemIndex < Length(FFilteredIndices)) then
  begin
    modelIdx := FFilteredIndices[ItemIndex];
    if (modelIdx >= 0) and (modelIdx < FModel.Count) then
    begin
      item := FModel[modelIdx];
      if item.IsDirectory then
        NavigateTo(item.FullPath, True)
      else
        LaunchFile(item.FullPath);
    end;
  end;
end;

procedure TFileSamaWindow.HandleSearchChange(Sender: TObject; const AText: string);
var
  query: string;
begin
  FFilterQuery := Trim(AText);
  if FSearchRecursive or ((FFilterQuery <> '') and (FFilterQuery[0] = Ord('*'))) then
  begin
    query := FFilterQuery;
    if (query <> '') and (query[0] = Ord('*')) then
      query := Trim(Copy(query, 1, Length(query) - 1));
    if query <> '' then
      FModel.SearchRecursive(FModel.CurrentPath, query)
    else
      FModel.ScanDirectory(FModel.CurrentPath);
  end;
  RefreshTable();
end;

procedure TFileSamaWindow.ActionBack(Sender: TObject);
begin
  if FHistoryIndex > 0 then
  begin
    Dec(FHistoryIndex);
    NavigateTo(FHistory[FHistoryIndex], False);
  end;
end;

procedure TFileSamaWindow.ActionForward(Sender: TObject);
begin
  if FHistoryIndex < FHistory.Count - 1 then
  begin
    Inc(FHistoryIndex);
    NavigateTo(FHistory[FHistoryIndex], False);
  end;
end;

procedure TFileSamaWindow.ActionUp(Sender: TObject);
begin
  NavigateTo(GetParentPath(FModel.CurrentPath), True);
end;

procedure TFileSamaWindow.ActionHome(Sender: TObject);
begin
  NavigateTo(GetHomeDir(), True);
end;

procedure TFileSamaWindow.ActionRefresh(Sender: TObject);
begin
  NavigateTo(FModel.CurrentPath, False);
end;

procedure TFileSamaWindow.ActionNewFolder(Sender: TObject);
begin
  MenuNewFolder(nil);
end;

procedure TFileSamaWindow.ActionToggleHidden(Sender: TObject; AToggled: Boolean);
var
  mi: TFtMenuItem;
begin
  FModel.ShowHidden := AToggled;
  mi := FindMenuItem('showHiddenItem');
  if mi <> nil then
    mi.Checked := AToggled;
  NavigateTo(FModel.CurrentPath, False);
end;

procedure TFileSamaWindow.UpdateViewModeButton();
var
  iconName, tipText: string;
begin
  if FBtnViewMode = nil then Exit;

  if FViewMode = fsvmList then
  begin
    iconName := 'view-grid';
    tipText := 'Grid View';
  end
  else
  begin
    iconName := 'view-list';
    tipText := 'List View';
  end;

  FBtnViewMode.SetIconSVG(FtApp().GetIconSvg(iconName, FtApp().DarkMode));
  FBtnViewMode.Hint := tipText;
end;

procedure TFileSamaWindow.ActionToggleViewMode(Sender: TObject);
begin
  if FViewMode = fsvmList then
    SetViewMode(fsvmGrid)
  else
    SetViewMode(fsvmList);
end;

procedure TFileSamaWindow.ActionViewList(Sender: TObject);
begin
  SetViewMode(fsvmList);
end;

procedure TFileSamaWindow.ActionViewGrid(Sender: TObject);
begin
  SetViewMode(fsvmGrid);
end;

procedure TFileSamaWindow.UpdateTableSortIndicators();
var
  i: Int32;
begin
  if FFileTable = nil then Exit;
  for i := 0 to FFileTable.ColumnCount - 1 do
  begin
    if i = FModel.SortColumn then
    begin
      if FModel.SortAscending then
        FFileTable.Columns[i].SortOrder := ftsoAscending
      else
        FFileTable.Columns[i].SortOrder := ftsoDescending;
    end
    else
      FFileTable.Columns[i].SortOrder := ftsoNone;
  end;
end;

procedure TFileSamaWindow.HandleColumnClick(Sender: TObject; ColumnIndex: Int32);
begin
  if FModel.SortColumn = ColumnIndex then
    FModel.Sort(ColumnIndex, not FModel.SortAscending)
  else
    FModel.Sort(ColumnIndex, True);
  UpdateTableSortIndicators();
  RefreshTable();
end;

procedure TFileSamaWindow.MenuNewFolder(Sender: TObject);
var
  folderName: string;
  i: Int32;
begin
  folderName := 'New Folder';
  i := 1;
  while DirectoryExists(FModel.CurrentPath + '/' + folderName) do
  begin
    Inc(i);
    folderName := Format('New Folder %d', [i]);
  end;

  if CreateNewFolder(FModel.CurrentPath, folderName) then
    NavigateTo(FModel.CurrentPath, False);
end;

procedure TFileSamaWindow.MenuProperties(Sender: TObject);
var
  items: TFileItemArray;
begin
  if GetSelectedItems(items) and (Length(items) > 0) then
  begin
    if Length(items) = 1 then
      TFilePropertiesDialog.Execute(items[0], Self)
    else
      TFilePropertiesDialog.Execute(items, Self);
  end
  else
    TFilePropertiesDialog.Execute(FModel.CurrentPath, Self);
end;

type
  TRenamePromptSession = class
  private
    FWindow: TFtWindow;
    FEntry: TFtTextInput;
    procedure HandleCancel(Sender: TObject);
    procedure HandleRename(Sender: TObject);
    procedure HandleSubmit(Sender: TObject; const AText: string);
    procedure HandleKey(Sender: TObject; AKey: UInt32; AIsDown: Boolean);
  public
    constructor Create(AWin: TFtWindow; AEnt: TFtTextInput);
  end;

constructor TRenamePromptSession.Create(AWin: TFtWindow; AEnt: TFtTextInput);
begin
  inherited Create();
  FWindow := AWin;
  FEntry := AEnt;
end;

procedure TRenamePromptSession.HandleCancel(Sender: TObject);
begin
  FWindow.ModalResult := FT_MODAL_CANCEL;
  FWindow.Hide();
end;

procedure TRenamePromptSession.HandleRename(Sender: TObject);
begin
  FWindow.ModalResult := FT_MODAL_OK;
  FWindow.Hide();
end;

procedure TRenamePromptSession.HandleSubmit(Sender: TObject; const AText: string);
begin
  FWindow.ModalResult := FT_MODAL_OK;
  FWindow.Hide();
end;

procedure TRenamePromptSession.HandleKey(Sender: TObject; AKey: UInt32; AIsDown: Boolean);
begin
  if not AIsDown then Exit;
  if AKey = $FF1B then
  begin
    FWindow.ModalResult := FT_MODAL_CANCEL;
    FWindow.Hide();
  end
  else if (AKey = $FF0D) or (AKey = $FF8D) then
  begin
    FWindow.ModalResult := FT_MODAL_OK;
    FWindow.Hide();
  end;
end;

function TFileSamaWindow.PromptRename(const ACurrentName: string; out ANewName: string): Boolean;
var
  dlg: TFtWindow;
  lbl: TFtLabel;
  entry: TFtTextInput;
  btnCancel, btnRename: TFtButton;
  session: TRenamePromptSession;
  res: Int32;
  val: string;
begin
  Result := False;
  ANewName := '';
  dlg := TFtWindow.Create(380, 140, 'Rename');
  dlg.WindowType := ftwtDialog;
  try
    lbl := TFtLabel.CreateBoundsWithText(dlg, 20, 16, 340, 20, 'Enter a new name:');
    entry := TFtTextInput.CreateBoundsWithText(dlg, 20, 44, 340, 32, ACurrentName);
    btnCancel := TFtButton.CreateBoundsWithCaption(dlg, 180, 92, 80, 30, 'Cancel');
    btnRename := TFtButton.CreateBoundsWithCaption(dlg, 270, 92, 90, 30, 'Rename');

    session := TRenamePromptSession.Create(dlg, entry);
    try
      btnCancel.OnClick := @session.HandleCancel;
      btnRename.OnClick := @session.HandleRename;
      entry.OnSubmit := @session.HandleSubmit;
      dlg.OnKey := @session.HandleKey;

      dlg.Show();
      entry.SetFocus();
      Inc(FModalDepth);
      try
        res := dlg.ShowModal();
      finally
        Dec(FModalDepth);
      end;
      if res = FT_MODAL_OK then
      begin
        val := Trim(entry.Text);
        if (val <> '') and (val <> ACurrentName) then
        begin
          ANewName := val;
          Result := True;
        end;
      end;
    finally
      session.Free();
    end;
  finally
    dlg.Free();
  end;
end;

procedure TFileSamaWindow.HandleWindowKey(Sender: TObject; AKey: UInt32; AIsDown: Boolean);
var
  mods: UInt32;
  hasCtrl, hasShift, hasAlt: Boolean;
begin
  if not AIsDown then Exit;

  if (FSearchEntry <> nil) and FSearchEntry.Focused then
  begin
    if AKey = $FF1B then
    begin
      FSearchEntry.Text := '';
      FFilterQuery := '';
      if FSearchRecursive then
        FModel.ScanDirectory(FModel.CurrentPath);
      RefreshTable();
      if FViewMode = fsvmList then
      begin
        if FFileTable <> nil then FFileTable.SetFocus();
      end
      else
      begin
        if FFileGrid <> nil then FFileGrid.SetFocus();
      end;
    end
    else if (AKey = $FF0D) or (AKey = $FF8D) then
    begin
      if FViewMode = fsvmList then
      begin
        if FFileTable <> nil then FFileTable.SetFocus();
      end
      else
      begin
        if FFileGrid <> nil then FFileGrid.SetFocus();
      end;
    end;
    Exit;
  end;

  if (FPathBar <> nil) and (FPathBar.Mode = ftpbmEdit) then
    Exit;

  mods := FtApp().GetKeyboardModifiers();
  hasCtrl := (mods and FT_KEY_MOD_CONTROL) <> 0;
  hasShift := (mods and FT_KEY_MOD_SHIFT) <> 0;
  hasAlt := (mods and FT_KEY_MOD_ALT) <> 0;

  if (AKey = $FF08) and not hasCtrl and not hasAlt then
  begin
    if hasShift then
      ActionForward(nil)
    else if FHistoryIndex > 0 then
      ActionBack(nil)
    else
      ActionUp(nil);
    Exit;
  end;

  if AKey = $FF1B then
  begin
    if FFileTable <> nil then FFileTable.ClearSelection();
    if FFileGrid <> nil then FFileGrid.ClearSelection();
    UpdateStatusBar();
    Exit;
  end;

  if AKey = $FFBF then
  begin
    MenuRename(nil);
    Exit;
  end;

  if AKey = $FFC2 then
  begin
    MenuRefresh(nil);
    Exit;
  end;

  if AKey = $FFFF then
  begin
    if hasShift then
      MenuDeletePermanent(nil)
    else
      MenuDelete(nil);
    Exit;
  end;

  if hasAlt then
  begin
    if AKey = $FF52 then begin ActionUp(nil); Exit; end;
    if AKey = $FF50 then begin ActionHome(nil); Exit; end;
    if AKey = $FF51 then begin ActionBack(nil); Exit; end;
    if AKey = $FF53 then begin ActionForward(nil); Exit; end;
    if (AKey = $FF0D) or (AKey = $FF8D) then begin MenuProperties(nil); Exit; end;
  end;

  if hasCtrl then
  begin
    if (AKey = $FF09) or (AKey = $FE20) then
    begin
      if hasShift or (AKey = $FE20) then
        SwitchTabRelative(-1)
      else
        SwitchTabRelative(1);
      Exit;
    end;
    if hasShift and ((AKey = $6E) or (AKey = $4E)) then begin MenuNewFolder(nil); Exit; end;
    if hasShift and ((AKey = $74) or (AKey = $54)) then begin MenuOpenTerminal(nil); Exit; end;
    if (not hasShift) and ((AKey = $74) or (AKey = $54)) then begin OpenNewTab(GetCurrentPath(), True); Exit; end;
    if (not hasShift) and ((AKey = $77) or (AKey = $57)) then begin CloseTab(FActiveTabIndex); Exit; end;
    if (AKey = $63) or (AKey = $43) then begin MenuCopy(nil); Exit; end;
    if (AKey = $78) or (AKey = $58) then begin MenuCut(nil); Exit; end;
    if (AKey = $76) or (AKey = $56) then begin MenuPaste(nil); Exit; end;
    if (AKey = $61) or (AKey = $41) then begin MenuSelectAll(nil); Exit; end;
    if (AKey = $68) or (AKey = $48) then begin MenuToggleHidden(nil); Exit; end;
    if (AKey = $6C) or (AKey = $4C) then begin MenuGoLocation(nil); Exit; end;
    if hasShift and ((AKey = $66) or (AKey = $46)) then begin MenuSearchRecursive(nil); Exit; end;
    if (AKey = $66) or (AKey = $46) then begin MenuSearch(nil); Exit; end;
    if (AKey = $71) or (AKey = $51) then begin MenuQuit(nil); Exit; end;
    if AKey = $31 then begin SetViewMode(fsvmList); Exit; end;
    if AKey = $32 then begin SetViewMode(fsvmGrid); Exit; end;
    if (AKey = $002B) or (AKey = $003D) or (AKey = $FFAB) then
    begin
      if (FViewMode = fsvmGrid) and (FFileGrid <> nil) then
        FFileGrid.ZoomIn();
      Exit;
    end;
    if (AKey = $002D) or (AKey = $FFAD) then
    begin
      if (FViewMode = fsvmGrid) and (FFileGrid <> nil) then
        FFileGrid.ZoomOut();
      Exit;
    end;
    if (AKey = $0030) or (AKey = $FFB0) then
    begin
      if (FViewMode = fsvmGrid) and (FFileGrid <> nil) then
        FFileGrid.ZoomLevel := ftizNormal;
      Exit;
    end;
  end;
end;

procedure TFileSamaWindow.MenuQuit(Sender: TObject);
begin
  Close();
end;

procedure TFileSamaWindow.MenuSearch(Sender: TObject);
begin
  if FSearchEntry <> nil then
  begin
    FSearchEntry.SetFocus();
    FSearchEntry.SelectAll();
  end;
end;

procedure TFileSamaWindow.MenuSearchRecursive(Sender: TObject);
begin
  FSearchRecursive := not FSearchRecursive;
  if FSearchEntry <> nil then
  begin
    FSearchEntry.SetFocus();
    FSearchEntry.SelectAll();
  end;
  if FFilterQuery <> '' then
  begin
    if FSearchRecursive then
      FModel.SearchRecursive(FModel.CurrentPath, FFilterQuery)
    else
      FModel.ScanDirectory(FModel.CurrentPath);
    RefreshTable();
  end;
end;

procedure TFileSamaWindow.MenuGoLocation(Sender: TObject);
begin
  if FPathBar <> nil then
  begin
    if FPathBar.Mode = ftpbmBreadcrumbs then
      FPathBar.Mode := ftpbmEdit
    else
      FPathBar.Mode := ftpbmBreadcrumbs;
  end;
end;

procedure TFileSamaWindow.MenuCut(Sender: TObject);
var
  items: TFileItemArray;
  paths: array of string;
  i: Int32;
begin
  if GetSelectedItems(items) then
  begin
    SetLength(paths, Length(items));
    for i := 0 to Length(items) - 1 do
      paths[i] := items[i].FullPath;
    SetFileClipboard(paths, True);
    if FStatusText <> nil then
    begin
      if Length(paths) = 1 then
        FStatusText.Text := Format('Cut "%s" to clipboard', [items[0].Name])
      else
        FStatusText.Text := Format('Cut %d items to clipboard', [Length(paths)]);
    end;
  end;
end;

procedure TFileSamaWindow.MenuCopy(Sender: TObject);
var
  items: TFileItemArray;
  paths: array of string;
  i: Int32;
begin
  if GetSelectedItems(items) then
  begin
    SetLength(paths, Length(items));
    for i := 0 to Length(items) - 1 do
      paths[i] := items[i].FullPath;
    SetFileClipboard(paths, False);
    if FStatusText <> nil then
    begin
      if Length(paths) = 1 then
        FStatusText.Text := Format('Copied "%s" to clipboard', [items[0].Name])
      else
        FStatusText.Text := Format('Copied %d items to clipboard', [Length(paths)]);
    end;
  end;
end;

procedure TFileSamaWindow.PollOpsMessages();
var
  msg: TFileOpsIpcMessage;
  cleanDst, cleanCur: string;
begin
  if FOpsClient = nil then Exit;
  if not FOpsClient.Connected then
    FOpsClient.Connect();

  if not FOpsClient.Connected then Exit;

  while FOpsClient.ReadMessage(msg) do
  begin
    try
      if msg.Evt = 'complete' then
      begin
        cleanDst := CleanSlashes(msg.Destination);
        cleanCur := CleanSlashes(FModel.CurrentPath);

        if (cleanDst = cleanCur) or
           (msg.OpType = 'delete') or (msg.OpType = 'trash') or (msg.OpType = 'move') or
           (msg.OpType = 'copy') then
        begin
          FModel.ScanDirectory(FModel.CurrentPath);
          RefreshTable();
          if FStatusText <> nil then
          begin
            if msg.Success then
              FStatusText.Text := Format('Operation completed: %d item(s)', [msg.Count])
            else if msg.Error <> '' then
              FStatusText.Text := 'Operation error: ' + msg.Error;
          end;
        end;
      end
      else if msg.Evt = 'progress' then
      begin
        if (msg.Status = 'running') and (FStatusText <> nil) and (msg.CurrentFile <> '') then
          FStatusText.Text := Format('Processing "%s"...', [msg.CurrentFile]);
      end;
    finally
      msg.Free();
    end;
  end;
end;

procedure TFileSamaWindow.MenuPaste(Sender: TObject);
var
  jobId: string;
  pastedCount: Int32;
begin
  if (FOpsClient <> nil) and not FOpsClient.Connected then
    FOpsClient.Connect();

  if PasteClipboardAsync(FModel.CurrentPath, jobId, FOpsClient) then
  begin
    if FStatusText <> nil then
      FStatusText.Text := 'Pasting items in background...';
    PollOpsMessages();
  end
  else
  begin
    pastedCount := PasteClipboard(FModel.CurrentPath);
    if pastedCount > 0 then
    begin
      NavigateTo(FModel.CurrentPath, False);
      if FStatusText <> nil then
        FStatusText.Text := Format('Pasted %d item(s)', [pastedCount]);
    end;
  end;
end;

procedure TFileSamaWindow.MenuRename(Sender: TObject);
var
  item: TFileItem;
  newName, newPath: string;
begin
  if GetSelectedItem(item) then
  begin
    if PromptRename(item.Name, newName) then
    begin
      newPath := IncludeTrailingPathDelimiter(ExtractFilePath(item.FullPath)) + newName;
      if RenameItem(item.FullPath, newPath) then
      begin
        NavigateTo(FModel.CurrentPath, False);
        if FStatusText <> nil then
          FStatusText.Text := Format('Renamed to "%s"', [newName]);
      end;
    end;
  end;
end;

procedure TFileSamaWindow.MenuDelete(Sender: TObject);
var
  items: TFileItemArray;
  paths: array of string;
  i, count: Int32;
  jobId: string;
begin
  if GetSelectedItems(items) then
  begin
    SetLength(paths, Length(items));
    for i := 0 to Length(items) - 1 do
      paths[i] := items[i].FullPath;

    if (FOpsClient <> nil) and not FOpsClient.Connected then
      FOpsClient.Connect();

    if TrashItemsAsync(paths, jobId, FOpsClient) then
    begin
      if FStatusText <> nil then
        FStatusText.Text := Format('Moving %d item(s) to trash in background...', [Length(paths)]);
      PollOpsMessages();
    end
    else
    begin
      count := 0;
      for i := 0 to Length(items) - 1 do
      begin
        if TrashItem(items[i].FullPath) then
          Inc(count);
      end;
      if count > 0 then
      begin
        NavigateTo(FModel.CurrentPath, False);
        if FStatusText <> nil then
        begin
          if count = 1 then
            FStatusText.Text := Format('Moved "%s" to trash', [items[0].Name])
          else
            FStatusText.Text := Format('Moved %d items to trash', [count]);
        end;
      end;
    end;
  end;
end;

procedure TFileSamaWindow.MenuDeletePermanent(Sender: TObject);
var
  items: TFileItemArray;
  paths: array of string;
  i, count: Int32;
  promptMsg, jobId, trashInfo: string;
  confirmed, inTrash: Boolean;
begin
  if GetSelectedItems(items) then
  begin
    if Length(items) = 1 then
      promptMsg := Format('Are you sure you want to permanently delete "%s"?', [items[0].Name])
    else
      promptMsg := Format('Are you sure you want to permanently delete %d items?', [Length(items)]);

    Inc(FModalDepth);
    try
      confirmed := FtConfirm('Delete Permanently', promptMsg,
        'If you delete an item, it is permanently lost.');
    finally
      Dec(FModalDepth);
    end;

    if confirmed then
    begin
      inTrash := IsTrashPath(FModel.CurrentPath);
      SetLength(paths, Length(items));
      for i := 0 to Length(items) - 1 do
        paths[i] := items[i].FullPath;

      if (FOpsClient <> nil) and not FOpsClient.Connected then
        FOpsClient.Connect();

      if (not inTrash) and DeleteItemsAsync(paths, jobId, FOpsClient) then
      begin
        if FStatusText <> nil then
          FStatusText.Text := Format('Deleting %d item(s) in background...', [Length(paths)]);
        PollOpsMessages();
      end
      else
      begin
        count := 0;
        for i := 0 to Length(items) - 1 do
        begin
          if DeletePermanently(items[i].FullPath) then
          begin
            if inTrash then
            begin
              trashInfo := GetTrashInfoDir() + '/' + ExtractFileName(items[i].FullPath) + '.trashinfo';
              if FileExists(trashInfo) then
                DeleteFile(trashInfo);
            end;
            Inc(count);
          end;
        end;
        if count > 0 then
        begin
          NavigateTo(FModel.CurrentPath, False);
          if FStatusText <> nil then
          begin
            if count = 1 then
              FStatusText.Text := Format('Permanently deleted "%s"', [items[0].Name])
            else
              FStatusText.Text := Format('Permanently deleted %d items', [count]);
          end;
        end;
      end;
    end;
  end;
end;

procedure TFileSamaWindow.MenuSelectAll(Sender: TObject);
begin
  if FViewMode = fsvmList then
  begin
    if FFileTable <> nil then FFileTable.SelectAll();
  end
  else
  begin
    if FFileGrid <> nil then FFileGrid.SelectAll();
  end;
end;

procedure TFileSamaWindow.MenuToggleHidden(Sender: TObject);
begin
  FModel.ShowHidden := not FModel.ShowHidden;
  if Sender <> nil then
    TFtMenuItem(Sender).Checked := FModel.ShowHidden;
  NavigateTo(FModel.CurrentPath, False);
end;

procedure TFileSamaWindow.MenuAutoFitColumns(Sender: TObject);
begin
  if FFileTable <> nil then
    FFileTable.AutoFitColumns();
end;

procedure TFileSamaWindow.MenuResetColumns(Sender: TObject);
var
  i: Int32;
begin
  if FFileTable <> nil then
  begin
    for i := 0 to 3 do
    begin
      if i < FFileTable.ColumnCount then
        FFileTable.Columns[i].Width := DEFAULT_COL_WIDTHS[i];
    end;
  end;
end;

procedure TFileSamaWindow.MenuRefresh(Sender: TObject);
begin
  ActionRefresh(nil);
end;

procedure TFileSamaWindow.MenuGoHome(Sender: TObject);
begin
  NavigateTo(GetHomeDir(), True);
end;

procedure TFileSamaWindow.MenuGoDesktop(Sender: TObject);
begin
  NavigateTo(GetDesktopDir(), True);
end;

procedure TFileSamaWindow.MenuGoDocuments(Sender: TObject);
begin
  NavigateTo(GetDocumentsDir(), True);
end;

procedure TFileSamaWindow.MenuGoDownloads(Sender: TObject);
begin
  NavigateTo(GetDownloadsDir(), True);
end;

procedure TFileSamaWindow.MenuGoParent(Sender: TObject);
begin
  NavigateTo(GetParentPath(FModel.CurrentPath), True);
end;

procedure TFileSamaWindow.MenuGoRoot(Sender: TObject);
begin
  NavigateTo('/', True);
end;

procedure TFileSamaWindow.MenuOpenTerminal(Sender: TObject);
begin
  LaunchTerminalAt(FModel.CurrentPath);
end;

procedure TFileSamaWindow.MenuAbout(Sender: TObject);
begin
  FtShowInfo('About Samarinda Files',
    'A file manager built with Floria Toolkit',
    'Samarinda Files (filesama) is a file manager built on Floria Toolkit, ' +
    'with its window UI modelled in FTML and embedded into the executable.' + LineEnding +
    'Copyright (c) 2026 Dio Affriza');
end;

procedure TFileSamaWindow.MenuOpenSelection(Sender: TObject);
var
  item: TFileItem;
begin
  if GetSelectedItem(item) then
  begin
    if item.IsDirectory then
      NavigateTo(item.FullPath, True)
    else
      LaunchFile(item.FullPath);
  end;
end;

{ Multi-tab, Trash Banner, Inotify Watcher, Context Menus & XDND Implementation }

function HasMimeWord(const AMimeList, AWord: string): Boolean;
var
  sl: TList<string>;
  i: Int32;
  target: string;
begin
  Result := False;
  if (AMimeList = '') or (AWord = '') then Exit;
  target := LowerCase(AWord);
  sl := SplitLines(LowerCase(AMimeList));
  try
    for i := 0 to sl.Count - 1 do
      if Trim(sl[i]) = target then
        Exit(True);
  finally
    sl.Free();
  end;
end;

function PointInWidget(W: TFtWidget; AX, AY: Int32): Boolean;
begin
  Result := (W <> nil) and W.Showing and
            (AX >= W.X) and (AX < W.X + W.Width) and
            (AY >= W.Y) and (AY < W.Y + W.Height);
end;

function TFileSamaWindow.GetTabCount(): Int32;
begin
  if FTabs <> nil then
    Result := FTabs.Count
  else
    Result := 0;
end;

function TFileSamaWindow.GetTabPath(AIndex: Int32): string;
begin
  if (FTabs <> nil) and (AIndex >= 0) and (AIndex < FTabs.Count) then
    Result := FTabs[AIndex].CurrentPath
  else
    Result := '';
end;

function TFileSamaWindow.TabTitleForPath(const APath: string): string;
var
  clean: string;
begin
  clean := CleanSlashes(APath);
  if IsTrashPath(clean) and (clean = CleanSlashes(GetTrashFilesDir())) then
    Exit('Trash');
  if clean = '/' then
    Exit('/');
  Result := ExtractFileName(clean);
  if Result = '' then
    Result := clean;
end;

function TFileSamaWindow.ResolvePlaceNodePath(ANode: TFtTreeNode; out AIsTrash: Boolean; AAllowMount: Boolean): string;
var
  nodeName, targetPath, mountPath: string;
begin
  Result := '';
  AIsTrash := False;
  if (ANode = nil) or ANode.IsHeader then Exit;

  if (FPlacePaths <> nil) and (ANode.Tag >= 0) and (ANode.Tag < FPlacePaths.Count) then
  begin
    targetPath := FPlacePaths[ANode.Tag];
    if StartsStr('/dev/', targetPath) then
    begin
      if AAllowMount and MountBlockDevice(targetPath, mountPath) then
      begin
        FPlacePaths[ANode.Tag] := mountPath;
        Exit(mountPath);
      end
      else
      begin
        if AAllowMount and (FStatusText <> nil) then
          FStatusText.Text := 'Failed to mount ' + targetPath;
        Exit('');
      end;
    end;
    AIsTrash := IsTrashPath(targetPath);
    Exit(targetPath);
  end;

  nodeName := ANode.Text;
  if nodeName = 'Home' then Result := GetHomeDir()
  else if nodeName = 'Desktop' then Result := GetDesktopDir()
  else if nodeName = 'Documents' then Result := GetDocumentsDir()
  else if nodeName = 'Downloads' then Result := GetDownloadsDir()
  else if nodeName = 'Pictures' then Result := GetPicturesDir()
  else if nodeName = 'Music' then Result := GetMusicDir()
  else if nodeName = 'Videos' then Result := GetVideosDir()
  else if nodeName = 'Root' then Result := '/'
  else if nodeName = 'Trash' then
  begin
    Result := GetTrashFilesDir();
    AIsTrash := True;
  end;
end;

procedure TFileSamaWindow.UpdateContentBars();
var
  showTabs, showTrash, changed: Boolean;
  nbItem, bannerItem: TFloriaFTMLItem;
begin
  showTabs := (FTabs <> nil) and (FTabs.Count >= 2);
  showTrash := (FModel <> nil) and IsTrashPath(FModel.CurrentPath);
  changed := (showTabs <> FLastTabStripShown) or (showTrash <> FLastTrashBannerShown);

  nbItem := FindItem('tabNotebook');
  if nbItem <> nil then
  begin
    if showTabs then
    begin
      nbItem.Visible := True;
      nbItem.Height := 34;
    end
    else
    begin
      nbItem.Visible := False;
      nbItem.Height := 0;
    end;
  end;
  if FTabNotebook <> nil then
    FTabNotebook.Visible := showTabs;

  bannerItem := FindItem('trashBanner');
  if bannerItem <> nil then
  begin
    if showTrash then
    begin
      bannerItem.Visible := True;
      bannerItem.Height := 42;
    end
    else
    begin
      bannerItem.Visible := False;
      bannerItem.Height := 0;
    end;
  end;
  if FTrashBanner <> nil then
    FTrashBanner.Visible := showTrash;

  FLastTabStripShown := showTabs;
  FLastTrashBannerShown := showTrash;

  if changed then
    DoResize(Width, Height);
end;

procedure TFileSamaWindow.UpdateTrashBanner();
var
  inTrash, hasSel, hasDirSel: Boolean;
  items: TFileItemArray;
  trashCount: Int32;
  mi: TFtMenuItem;
begin
  inTrash := (FModel <> nil) and IsTrashPath(FModel.CurrentPath);
  hasSel := GetSelectedItems(items);
  hasDirSel := hasSel and (Length(items) > 0) and items[0].IsDirectory;

  mi := FindMenuItem('ctxOpenNewTabItem');
  if mi <> nil then mi.Enabled := hasDirSel;

  mi := FindMenuItem('ctxRestoreItem');
  if mi <> nil then mi.Enabled := inTrash and hasSel;

  mi := FindMenuItem('ctxDeleteItem');
  if mi <> nil then mi.Enabled := (not inTrash) and hasSel;

  mi := FindMenuItem('ctxDeletePermanentItem');
  if mi <> nil then mi.Enabled := hasSel;

  if inTrash then
  begin
    trashCount := FModel.Count;
    if FTrashBannerLabel <> nil then
      FTrashBannerLabel.Text := Format('Trash — %d item(s)', [trashCount]);
    if FBtnTrashRestore <> nil then
    begin
      if hasSel then
        FBtnTrashRestore.Text := 'Restore Selected'
      else
        FBtnTrashRestore.Text := 'Restore All';
      FBtnTrashRestore.Enabled := (trashCount > 0);
    end;
    if FBtnTrashEmpty <> nil then
      FBtnTrashEmpty.Enabled := (trashCount > 0) or (GetTrashItemCount() > 0);
  end;

  UpdateContentBars();
end;

procedure TFileSamaWindow.SaveCurrentTabState();
var
  tab: TFileTabState;
  items: TFileItemArray;
  i: Int32;
begin
  if (FTabs = nil) or (FActiveTabIndex < 0) or (FActiveTabIndex >= FTabs.Count) then Exit;
  tab := FTabs[FActiveTabIndex];
  tab.CurrentPath := CleanSlashes(FModel.CurrentPath);
  CopyStringList(FHistory, tab.History);
  tab.HistoryIndex := FHistoryIndex;
  tab.SortColumn := FModel.SortColumn;
  tab.SortAscending := FModel.SortAscending;
  tab.FilterQuery := FFilterQuery;
  tab.SearchRecursive := FSearchRecursive;
  if FFileTable <> nil then
  begin
    tab.ListScrollX := FFileTable.ScrollX;
    tab.ListScrollY := FFileTable.ScrollY;
  end;
  if FFileGrid <> nil then
  begin
    tab.GridScrollX := FFileGrid.ScrollX;
    tab.GridScrollY := FFileGrid.ScrollY;
  end;
  if GetSelectedItems(items) then
  begin
    SetLength(tab.SelectedPaths, Length(items));
    for i := 0 to Length(items) - 1 do
      tab.SelectedPaths[i] := items[i].FullPath;
  end
  else
    SetLength(tab.SelectedPaths, 0);
end;

procedure TFileSamaWindow.RestoreSelectionByPaths(const ASelected: array of string);
var
  i, j, modelIdx, firstMatch: Int32;
  targetPath: string;
begin
  if FFileTable <> nil then FFileTable.ClearSelection();
  if FFileGrid <> nil then FFileGrid.ClearSelection();
  if Length(ASelected) = 0 then Exit;

  firstMatch := -1;
  for i := 0 to Length(FFilteredIndices) - 1 do
  begin
    modelIdx := FFilteredIndices[i];
    if (modelIdx < 0) or (modelIdx >= FModel.Count) then Continue;
    targetPath := FModel[modelIdx].FullPath;
    for j := 0 to High(ASelected) do
    begin
      if ASelected[j] = targetPath then
      begin
        if FFileTable <> nil then FFileTable.SetRowSelected(i, True);
        if FFileGrid <> nil then FFileGrid.SetItemSelected(i, True);
        if firstMatch < 0 then firstMatch := i;
        Break;
      end;
    end;
  end;
  if firstMatch >= 0 then
  begin
    if FFileTable <> nil then FFileTable.SelectedRow := firstMatch;
    if FFileGrid <> nil then FFileGrid.SelectedIndex := firstMatch;
  end;
end;

function TFileSamaWindow.OpenNewTab(const APath: string; AMakeActive: Boolean): Int32;
var
  resolved: string;
  tab: TFileTabState;
begin
  Result := -1;
  if FTabs = nil then Exit;
  resolved := CleanSlashes(ExpandFileName(APath));
  if not DirectoryExists(resolved) then Exit;

  if (FTabs.Count > 0) and (FActiveTabIndex >= 0) then
    SaveCurrentTabState();

  tab := TFileTabState.Create(resolved);
  tab.SortColumn := FModel.SortColumn;
  tab.SortAscending := FModel.SortAscending;
  tab.History.Add(resolved);
  tab.HistoryIndex := 0;

  Result := FTabs.Count;
  FTabs.Add(tab);
  if FWatcher <> nil then
    FWatcher.AddWatch(resolved);

  FTabSwitching := True;
  try
    if FTabNotebook <> nil then
      FTabNotebook.AddTab(TabTitleForPath(resolved), True);

    if AMakeActive then
    begin
      FActiveTabIndex := Result;
      if FTabNotebook <> nil then
        FTabNotebook.ActiveIndex := Result;

      CopyStringList(tab.History, FHistory);
      FHistoryIndex := tab.HistoryIndex;
      FFilterQuery := '';
      FSearchRecursive := False;
      if FSearchEntry <> nil then FSearchEntry.Text := '';

      FModel.Sort(tab.SortColumn, tab.SortAscending);
      FModel.ScanDirectory(resolved);
      if FPathBar <> nil then FPathBar.Path := resolved;

      Title := ExtractFileName(resolved) + ' — Files';
      if Title = ' — Files' then
        Title := '/ — Files';

      RefreshTable();
      UpdateNavigationState();
      UpdateStatusBar();
    end;
    UpdateTrashBanner();
  finally
    FTabSwitching := False;
  end;
end;

procedure TFileSamaWindow.SwitchToTab(AIndex: Int32);
var
  tab: TFileTabState;
  query: string;
begin
  if (FTabs = nil) or (AIndex < 0) or (AIndex >= FTabs.Count) then Exit;
  if AIndex = FActiveTabIndex then Exit;

  FTabSwitching := True;
  try
    SaveCurrentTabState();
    FActiveTabIndex := AIndex;
    tab := FTabs[AIndex];

    if (FTabNotebook <> nil) and (FTabNotebook.ActiveIndex <> AIndex) then
      FTabNotebook.ActiveIndex := AIndex;

    CopyStringList(tab.History, FHistory);
    FHistoryIndex := tab.HistoryIndex;
    FFilterQuery := tab.FilterQuery;
    FSearchRecursive := tab.SearchRecursive;
    if FSearchEntry <> nil then
      FSearchEntry.Text := FFilterQuery;

    FModel.Sort(tab.SortColumn, tab.SortAscending);
    if FSearchRecursive and (FFilterQuery <> '') then
    begin
      query := FFilterQuery;
      if (query <> '') and (query[0] = Ord('*')) then
        query := Trim(Copy(query, 1, Length(query) - 1));
      if query <> '' then
        FModel.SearchRecursive(tab.CurrentPath, query)
      else
        FModel.ScanDirectory(tab.CurrentPath);
    end
    else
      FModel.ScanDirectory(tab.CurrentPath);
    tab.NeedsRefresh := False;

    if FPathBar <> nil then
      FPathBar.Path := tab.CurrentPath;

    Title := ExtractFileName(tab.CurrentPath) + ' — Files';
    if Title = ' — Files' then
      Title := '/ — Files';

    RefreshTable();
    RestoreSelectionByPaths(tab.SelectedPaths);
    if FFileTable <> nil then
      FFileTable.SetScrollPos(tab.ListScrollX, tab.ListScrollY);
    if FFileGrid <> nil then
      FFileGrid.SetScrollPos(tab.GridScrollX, tab.GridScrollY);

    UpdateNavigationState();
    UpdateStatusBar();
    UpdateTrashBanner();

    if FViewMode = fsvmList then
    begin
      if FFileTable <> nil then FFileTable.SetFocus();
    end
    else
    begin
      if FFileGrid <> nil then FFileGrid.SetFocus();
    end;
  finally
    FTabSwitching := False;
  end;
end;

procedure TFileSamaWindow.CloseTab(AIndex: Int32);
var
  closingTab: TFileTabState;
  nextIdx: Int32;
begin
  if (FTabs = nil) or (AIndex < 0) or (AIndex >= FTabs.Count) then Exit;

  if FTabs.Count <= 1 then
  begin
    Close();
    Exit;
  end;

  closingTab := FTabs[AIndex];
  if FWatcher <> nil then
    FWatcher.RemoveWatch(closingTab.CurrentPath);

  if AIndex = FActiveTabIndex then
  begin
    if AIndex < FTabs.Count - 1 then
      nextIdx := AIndex + 1
    else
      nextIdx := AIndex - 1;
    SwitchToTab(nextIdx);
  end;

  FTabSwitching := True;
  try
    if AIndex < FActiveTabIndex then
      Dec(FActiveTabIndex);

    if FTabNotebook <> nil then
    begin
      FTabNotebook.RemoveTab(AIndex);
      FTabNotebook.ActiveIndex := FActiveTabIndex;
    end;

    FTabs.Delete(AIndex);
    UpdateContentBars();
  finally
    FTabSwitching := False;
  end;
end;

procedure TFileSamaWindow.SwitchTabRelative(ADelta: Int32);
var
  newIdx: Int32;
begin
  if (FTabs = nil) or (FTabs.Count <= 1) then Exit;
  newIdx := (FActiveTabIndex + ADelta) mod FTabs.Count;
  if newIdx < 0 then
    newIdx := newIdx + FTabs.Count;
  SwitchToTab(newIdx);
end;

procedure TFileSamaWindow.HandleTabChange(Sender: TObject; NewIndex, OldIndex: Int32);
begin
  if FTabSwitching then Exit;
  SwitchToTab(NewIndex);
end;

procedure TFileSamaWindow.HandleTabClose(Sender: TObject; TabIndex: Int32; var CanClose: Boolean);
begin
  CanClose := False;
  CloseTab(TabIndex);
end;

procedure TFileSamaWindow.ReloadActiveTabPreservingState();
var
  items: TFileItemArray;
  selPaths: array of string;
  listSX, listSY, gridSX, gridSY: Float64;
  i: Int32;
  query: string;
begin
  if FModel = nil then Exit;
  if not DirectoryExists(FModel.CurrentPath) then
  begin
    NavigateTo(GetParentPath(FModel.CurrentPath), False);
    Exit;
  end;

  SetLength(selPaths, 0);
  if GetSelectedItems(items) then
  begin
    SetLength(selPaths, Length(items));
    for i := 0 to Length(items) - 1 do
      selPaths[i] := items[i].FullPath;
  end;

  listSX := 0.0; listSY := 0.0;
  gridSX := 0.0; gridSY := 0.0;
  if FFileTable <> nil then
  begin
    listSX := FFileTable.ScrollX;
    listSY := FFileTable.ScrollY;
  end;
  if FFileGrid <> nil then
  begin
    gridSX := FFileGrid.ScrollX;
    gridSY := FFileGrid.ScrollY;
  end;

  if FSearchRecursive and (FFilterQuery <> '') then
  begin
    query := FFilterQuery;
    if (query <> '') and (query[0] = Ord('*')) then
      query := Trim(Copy(query, 1, Length(query) - 1));
    if query <> '' then
      FModel.SearchRecursive(FModel.CurrentPath, query)
    else
      FModel.ScanDirectory(FModel.CurrentPath);
  end
  else
    FModel.ScanDirectory(FModel.CurrentPath);

  RefreshTable();
  RestoreSelectionByPaths(selPaths);

  if FFileTable <> nil then FFileTable.SetScrollPos(listSX, listSY);
  if FFileGrid <> nil then FFileGrid.SetScrollPos(gridSX, gridSY);

  if (FTabs <> nil) and (FActiveTabIndex >= 0) and (FActiveTabIndex < FTabs.Count) then
    FTabs[FActiveTabIndex].NeedsRefresh := False;

  UpdateStatusBar();
  UpdateTrashBanner();
end;

procedure TFileSamaWindow.PollDirectoryWatches();
var
  changedPaths: TWatchPathArray;
  i, t: Int32;
  chg, activePath: string;
  tab: TFileTabState;
  needActiveReload: Boolean;
begin
  if (FWatcher = nil) or (FTabs = nil) then Exit;

  if (not FIsDragging) and (FModalDepth = 0) and FHasDeferredRefresh then
  begin
    FHasDeferredRefresh := False;
    ReloadActiveTabPreservingState();
  end;

  changedPaths := FWatcher.Poll(150);
  if Length(changedPaths) = 0 then Exit;

  needActiveReload := False;
  activePath := CleanSlashes(FModel.CurrentPath);

  for i := 0 to High(changedPaths) do
  begin
    chg := CleanSlashes(changedPaths[i]);
    if chg = activePath then
      needActiveReload := True;

    for t := 0 to FTabs.Count - 1 do
    begin
      if t = FActiveTabIndex then Continue;
      tab := FTabs[t];
      if CleanSlashes(tab.CurrentPath) = chg then
        tab.NeedsRefresh := True;
    end;
  end;

  if needActiveReload then
  begin
    if FIsDragging or (FModalDepth > 0) then
      FHasDeferredRefresh := True
    else
      ReloadActiveTabPreservingState();
  end;
end;

procedure TFileSamaWindow.FlushWatches();
begin
  PollDirectoryWatches();
end;

procedure TFileSamaWindow.ActionTrashRestore(Sender: TObject);
var
  items: TFileItemArray;
  paths: array of string;
  i, count: Int32;
begin
  if not IsTrashPath(FModel.CurrentPath) then Exit;

  if GetSelectedItems(items) and (Length(items) > 0) then
  begin
    SetLength(paths, Length(items));
    for i := 0 to Length(items) - 1 do
      paths[i] := items[i].FullPath;
  end
  else
  begin
    SetLength(paths, FModel.Count);
    for i := 0 to FModel.Count - 1 do
      paths[i] := FModel[i].FullPath;
  end;

  if Length(paths) = 0 then Exit;
  count := RestoreTrashItems(paths);
  NavigateTo(FModel.CurrentPath, False);
  if FStatusText <> nil then
    FStatusText.Text := Format('Restored %d item(s) from Trash', [count]);
end;

procedure TFileSamaWindow.ActionEmptyTrash(Sender: TObject);
var
  confirmed: Boolean;
  i: Int32;
begin
  Inc(FModalDepth);
  try
    confirmed := FtConfirm('Empty Trash',
      'Are you sure you want to permanently erase all items in Trash?',
      'Items erased from Trash cannot be recovered.');
  finally
    Dec(FModalDepth);
  end;

  if not confirmed then Exit;

  if EmptyTrash() then
  begin
    if FTabs <> nil then
    begin
      for i := 0 to FTabs.Count - 1 do
      begin
        if (i <> FActiveTabIndex) and IsTrashPath(FTabs[i].CurrentPath) then
          FTabs[i].NeedsRefresh := True;
      end;
    end;
    if IsTrashPath(FModel.CurrentPath) then
      NavigateTo(FModel.CurrentPath, False)
    else
      UpdateTrashBanner();
    if FStatusText <> nil then
      FStatusText.Text := 'Trash emptied';
  end;
end;

procedure TFileSamaWindow.ActionPlaceOpenNewTab(Sender: TObject);
begin
  if FPlacesCtxTargetPath <> '' then
    OpenNewTab(FPlacesCtxTargetPath, True);
end;

procedure TFileSamaWindow.ActionPlaceEmptyTrash(Sender: TObject);
begin
  ActionEmptyTrash(Sender);
end;

procedure TFileSamaWindow.MenuOpenSelectionNewTab(Sender: TObject);
var
  item: TFileItem;
begin
  if GetSelectedItem(item) and item.IsDirectory then
    OpenNewTab(item.FullPath, True);
end;

procedure TFileSamaWindow.MenuRestoreSelection(Sender: TObject);
begin
  ActionTrashRestore(Sender);
end;

procedure TFileSamaWindow.HandleWindowMouseDown(Sender: TObject; AX, AY, AButton: Int32);
var
  idx, modelIdx: Int32;
  item: TFileItem;
  node: TFtTreeNode;
  placePath: string;
  isTrash, hitFlag: Boolean;
begin
  if AButton = 2 then // Middle-click
  begin
    if PointInWidget(FTabNotebook, AX, AY) then
    begin
      idx := FTabNotebook.TabIndexAt(AX, AY, hitFlag);
      if idx >= 0 then
        CloseTab(idx);
      Exit;
    end;

    if PointInWidget(FPlacesTree, AX, AY) then
    begin
      node := FPlacesTree.NodeAtPosition(AY, hitFlag);
      placePath := ResolvePlaceNodePath(node, isTrash, True);
      if placePath <> '' then
        OpenNewTab(placePath, True);
      Exit;
    end;

    idx := -1;
    if (FViewMode = fsvmList) and PointInWidget(FFileTable, AX, AY) then
      idx := FFileTable.ItemAtPosition(AX, AY)
    else if (FViewMode = fsvmGrid) and PointInWidget(FFileGrid, AX, AY) then
      idx := FFileGrid.ItemAtPosition(AX, AY);

    if (idx >= 0) and (idx < Length(FFilteredIndices)) then
    begin
      modelIdx := FFilteredIndices[idx];
      if (modelIdx >= 0) and (modelIdx < FModel.Count) then
      begin
        item := FModel[modelIdx];
        if item.IsDirectory then
          OpenNewTab(item.FullPath, True);
      end;
    end;
    Exit;
  end;

  if (AButton = 3) and PointInWidget(FPlacesTree, AX, AY) and (FPlacesContextMenu <> nil) then
  begin
    node := FPlacesTree.NodeAtPosition(AY, hitFlag);
    placePath := ResolvePlaceNodePath(node, isTrash, False);
    if (placePath <> '') or isTrash then
    begin
      FPlacesCtxTargetPath := placePath;
      FPlacesCtxIsTrash := isTrash;
      FPlacesContextMenu.Clear();
      if placePath <> '' then
        FPlacesContextMenu.AddItem('Open in New Tab', @ActionPlaceOpenNewTab);
      if isTrash then
      begin
        if placePath <> '' then
          FPlacesContextMenu.AddSeparator();
        FPlacesContextMenu.AddItem('Empty Trash...', @ActionPlaceEmptyTrash);
      end;
      FPlacesContextMenu.Show(AX, AY);
    end;
  end;
end;

procedure TFileSamaWindow.ClearDropHighlights();
begin
  if FTabNotebook <> nil then FTabNotebook.DropHighlightIndex := -1;
  if FPathBar <> nil then FPathBar.DropHighlightSegment := -1;
  if FPlacesTree <> nil then FPlacesTree.DropHighlightNode := nil;
  if FFileTable <> nil then FFileTable.DropHighlightRow := -1;
  if FFileGrid <> nil then FFileGrid.DropHighlightIndex := -1;
end;

function TFileSamaWindow.ResolveDropTarget(AX, AY: Int32; out ADestDir: string;
                                           out ADestIsTrash: Boolean; AHighlight: Boolean): Boolean;
var
  tabIdx, segIdx, itemIdx, modelIdx: Int32;
  segPath, placePath: string;
  node: TFtTreeNode;
  item: TFileItem;
  hitFlag: Boolean;
begin
  Result := False;
  ADestDir := '';
  ADestIsTrash := False;

  if AHighlight then
    ClearDropHighlights();

  if PointInWidget(FTabNotebook, AX, AY) then
  begin
    tabIdx := FTabNotebook.TabIndexAt(AX, AY, hitFlag);
    if (tabIdx >= 0) and (tabIdx < GetTabCount()) then
    begin
      ADestDir := GetTabPath(tabIdx);
      ADestIsTrash := IsTrashPath(ADestDir);
      if AHighlight then FTabNotebook.DropHighlightIndex := tabIdx;
      Exit(ADestDir <> '');
    end;
  end;

  if (FPathBar <> nil) and PointInWidget(FPathBar, AX, AY) and (FPathBar.Mode = ftpbmBreadcrumbs) then
  begin
    segIdx := FPathBar.HitTestSegment(AX, AY);
    if segIdx >= 0 then
    begin
      segPath := FPathBar.GetSegmentPath(segIdx);
      if (segPath <> '') and DirectoryExists(segPath) then
      begin
        ADestDir := segPath;
        ADestIsTrash := IsTrashPath(segPath);
        if AHighlight then FPathBar.DropHighlightSegment := segIdx;
        Exit(True);
      end;
    end;
  end;

  if (FPlacesTree <> nil) and PointInWidget(FPlacesTree, AX, AY) then
  begin
    node := FPlacesTree.NodeAtPosition(AY, hitFlag);
    placePath := ResolvePlaceNodePath(node, ADestIsTrash, False);
    if ADestIsTrash or ((placePath <> '') and DirectoryExists(placePath)) then
    begin
      if ADestIsTrash and (placePath = '') then
        ADestDir := GetTrashFilesDir()
      else
        ADestDir := placePath;
      if AHighlight then FPlacesTree.DropHighlightNode := node;
      Exit(True);
    end;
  end;

  if (FViewMode = fsvmList) and PointInWidget(FFileTable, AX, AY) then
  begin
    itemIdx := FFileTable.ItemAtPosition(AX, AY);
    if (itemIdx >= 0) and (itemIdx < Length(FFilteredIndices)) then
    begin
      modelIdx := FFilteredIndices[itemIdx];
      if (modelIdx >= 0) and (modelIdx < FModel.Count) then
      begin
        item := FModel[modelIdx];
        if item.IsDirectory then
        begin
          ADestDir := item.FullPath;
          ADestIsTrash := IsTrashPath(ADestDir);
          if AHighlight then FFileTable.DropHighlightRow := itemIdx;
          Exit(True);
        end;
      end;
    end;
    if DirectoryExists(FModel.CurrentPath) and not IsTrashPath(FModel.CurrentPath) then
    begin
      ADestDir := FModel.CurrentPath;
      ADestIsTrash := False;
      Exit(True);
    end;
  end;

  if (FViewMode = fsvmGrid) and PointInWidget(FFileGrid, AX, AY) then
  begin
    itemIdx := FFileGrid.ItemAtPosition(AX, AY);
    if (itemIdx >= 0) and (itemIdx < Length(FFilteredIndices)) then
    begin
      modelIdx := FFilteredIndices[itemIdx];
      if (modelIdx >= 0) and (modelIdx < FModel.Count) then
      begin
        item := FModel[modelIdx];
        if item.IsDirectory then
        begin
          ADestDir := item.FullPath;
          ADestIsTrash := IsTrashPath(ADestDir);
          if AHighlight then FFileGrid.DropHighlightIndex := itemIdx;
          Exit(True);
        end;
      end;
    end;
    if DirectoryExists(FModel.CurrentPath) and not IsTrashPath(FModel.CurrentPath) then
    begin
      ADestDir := FModel.CurrentPath;
      ADestIsTrash := False;
      Exit(True);
    end;
  end;
end;

function TFileSamaWindow.ExecuteFileTransfer(const ASources: array of string; const ADestDir: string;
                                             AAction: TFtDropAction; ADestIsTrash: Boolean): Boolean;
var
  validSrcs: array of string;
  cleanDest, s, srcParent, jobId, linkPath, opType: string;
  i, count: Int32;
  doMove: Boolean;
begin
  Result := False;
  if Length(ASources) = 0 then Exit;
  cleanDest := CleanSlashes(ADestDir);

  if ADestIsTrash then
  begin
    SetLength(validSrcs, 0);
    for i := 0 to High(ASources) do
    begin
      s := CleanSlashes(ASources[i]);
      if (FileExists(s) or DirectoryExists(s)) and not IsTrashPath(s) then
      begin
        SetLength(validSrcs, Length(validSrcs) + 1);
        validSrcs[High(validSrcs)] := s;
      end;
    end;
    if Length(validSrcs) = 0 then Exit;

    if TrashItemsAsync(validSrcs, jobId, FOpsClient) then
    begin
      if FStatusText <> nil then
        FStatusText.Text := Format('Moving %d item(s) to trash...', [Length(validSrcs)]);
      PollOpsMessages();
      Exit(True);
    end
    else
    begin
      count := 0;
      for i := 0 to High(validSrcs) do
        if TrashItem(validSrcs[i]) then Inc(count);
      if count > 0 then
      begin
        NavigateTo(FModel.CurrentPath, False);
        if FStatusText <> nil then
          FStatusText.Text := Format('Moved %d item(s) to trash', [count]);
        Exit(True);
      end;
    end;
    Exit(False);
  end;

  if not DirectoryExists(cleanDest) then Exit;

  if AAction = ftdaLink then
  begin
    count := 0;
    for i := 0 to High(ASources) do
    begin
      if CreateSymlink(ASources[i], cleanDest, linkPath) then
        Inc(count);
    end;
    if count > 0 then
    begin
      NavigateTo(FModel.CurrentPath, False);
      if FStatusText <> nil then
        FStatusText.Text := Format('Created %d symlink(s)', [count]);
      Exit(True);
    end;
    Exit(False);
  end;

  doMove := (AAction = ftdaMove);
  SetLength(validSrcs, 0);
  for i := 0 to High(ASources) do
  begin
    s := CleanSlashes(ASources[i]);
    if not FileExists(s) and not DirectoryExists(s) then Continue;
    if s = cleanDest then Continue;
    if StartsStr(s + '/', cleanDest) then Continue;
    srcParent := CleanSlashes(ExtractFileDir(s));
    if doMove and (srcParent = cleanDest) then Continue;
    SetLength(validSrcs, Length(validSrcs) + 1);
    validSrcs[High(validSrcs)] := s;
  end;
  if Length(validSrcs) = 0 then Exit(False);

  if doMove then opType := 'move' else opType := 'copy';
  if TransferItemsAsync(opType, validSrcs, cleanDest, 'prompt', jobId, FOpsClient) then
  begin
    if FStatusText <> nil then
      FStatusText.Text := Format('Transferring %d item(s) in background...', [Length(validSrcs)]);
    PollOpsMessages();
    Exit(True);
  end
  else
  begin
    count := 0;
    for i := 0 to High(validSrcs) do
      if CopyOrMoveItemSync(validSrcs[i], cleanDest, doMove) then
        Inc(count);
    if count > 0 then
    begin
      NavigateTo(FModel.CurrentPath, False);
      if FStatusText <> nil then
      begin
        if doMove then
          FStatusText.Text := Format('Moved %d item(s)', [count])
        else
          FStatusText.Text := Format('Copied %d item(s)', [count]);
      end;
      Exit(True);
    end;
  end;
end;

function TFileSamaWindow.PerformDropPaths(const APaths: array of string; const ADestDir: string;
                                          AAction: TFtDropAction; AState: UInt32; ADestIsTrash: Boolean): Boolean;
var
  resolvedAct: TFtDropAction;
  hasCtrl, hasShift, hasAlt: Boolean;
begin
  Result := False;
  if Length(APaths) = 0 then Exit;

  if ADestIsTrash then
    Exit(ExecuteFileTransfer(APaths, ADestDir, ftdaMove, True));

  hasShift := (AState and FT_KEY_MOD_SHIFT) <> 0;
  hasCtrl := (AState and FT_KEY_MOD_CONTROL) <> 0;
  hasAlt := (AState and FT_KEY_MOD_ALT) <> 0;

  if hasAlt or (AAction = ftdaAsk) then
    resolvedAct := ftdaAsk
  else if hasCtrl and hasShift then
    resolvedAct := ftdaLink
  else if hasCtrl then
    resolvedAct := ftdaCopy
  else if hasShift then
    resolvedAct := ftdaMove
  else if AAction = ftdaLink then
    resolvedAct := ftdaLink
  else if AreSameFilesystem(APaths[0], ADestDir) then
    resolvedAct := ftdaMove
  else
    resolvedAct := ftdaCopy;

  if resolvedAct = ftdaAsk then
    Exit(False);

  Result := ExecuteFileTransfer(APaths, ADestDir, resolvedAct, False);
end;

procedure TFileSamaWindow.StartDragFromCurrentView(AX, AY: Int32);
var
  items: TFileItemArray;
  uriBuf, s: string;
  i: Int32;
begin
  if not GetSelectedItems(items) then Exit;
  if Length(items) = 0 then Exit;

  SetLength(FCurrentDragSources, Length(items));
  uriBuf := '';
  for i := 0 to Length(items) - 1 do
  begin
    s := items[i].FullPath;
    FCurrentDragSources[i] := s;
    uriBuf := uriBuf + PathToUri(s) + #13#10;
  end;

  FIsDragging := True;
  try
    Self.BeginDragUris(uriBuf, FT_DND_ALLOW_COPY or FT_DND_ALLOW_MOVE or FT_DND_ALLOW_LINK);
  finally
    FIsDragging := False;
    SetLength(FCurrentDragSources, 0);
    ClearDropHighlights();
    if FHasDeferredRefresh and (FModalDepth = 0) then
    begin
      FHasDeferredRefresh := False;
      ReloadActiveTabPreservingState();
    end;
  end;
end;

procedure TFileSamaWindow.HandleTableStartDrag(Sender: TObject; RowIndex, AX, AY: Int32);
begin
  if (RowIndex >= 0) and (FFileTable <> nil) then
  begin
    if not FFileTable.IsRowSelected(RowIndex) then
    begin
      FFileTable.ClearSelection();
      FFileTable.SelectedRow := RowIndex;
    end;
  end;
  StartDragFromCurrentView(AX, AY);
end;

procedure TFileSamaWindow.HandleIconViewStartDrag(Sender: TObject; ItemIndex, AX, AY: Int32);
begin
  if (ItemIndex >= 0) and (FFileGrid <> nil) then
  begin
    if not FFileGrid.IsItemSelected(ItemIndex) then
    begin
      FFileGrid.ClearSelection();
      FFileGrid.SelectedIndex := ItemIndex;
    end;
  end;
  StartDragFromCurrentView(AX, AY);
end;

function TFileSamaWindow.HandleWindowDropEnter(Sender: TObject; AX, AY: Int32; const AMimeTypes: string; AActions: Int32): TFtDropAction;
begin
  FXdndCanAccept := HasMimeWord(AMimeTypes, 'text/uri-list') or
                    HasMimeWord(AMimeTypes, 'text/plain;charset=utf-8') or
                    HasMimeWord(AMimeTypes, 'text/plain') or
                    HasMimeWord(AMimeTypes, 'utf8_string') or
                    HasMimeWord(AMimeTypes, 'string');
  if FXdndCanAccept then
    Result := ftdaCopy
  else
    Result := ftdaNone;
end;

function TFileSamaWindow.HandleWindowDropOver(Sender: TObject; AX, AY: Int32; AState: UInt32; APreferredAction: TFtDropAction): TFtDropAction;
var
  destDir: string;
  destIsTrash, hasShift, hasCtrl, hasAlt: Boolean;
begin
  Result := ftdaNone;
  if not FXdndCanAccept then Exit;

  if not ResolveDropTarget(AX, AY, destDir, destIsTrash, True) then
    Exit(ftdaNone);

  if destIsTrash then
    Exit(ftdaMove);

  hasShift := (AState and FT_KEY_MOD_SHIFT) <> 0;
  hasCtrl := (AState and FT_KEY_MOD_CONTROL) <> 0;
  hasAlt := (AState and FT_KEY_MOD_ALT) <> 0;

  if hasAlt or (APreferredAction = ftdaAsk) then
    Result := ftdaAsk
  else if hasCtrl and hasShift then
    Result := ftdaLink
  else if hasCtrl then
    Result := ftdaCopy
  else if hasShift then
    Result := ftdaMove
  else if Length(FCurrentDragSources) > 0 then
  begin
    if AreSameFilesystem(FCurrentDragSources[0], destDir) then
      Result := ftdaMove
    else
      Result := ftdaCopy;
  end
  else if APreferredAction in [ftdaCopy, ftdaMove, ftdaLink] then
    Result := APreferredAction
  else
    Result := ftdaCopy;
end;

procedure TFileSamaWindow.HandleWindowDropLeave(Sender: TObject);
begin
  ClearDropHighlights();
end;

function TFileSamaWindow.HandleWindowDropData(Sender: TObject; AX, AY: Int32; AAction: TFtDropAction; AState: UInt32; const AMimeType, AData: string): Boolean;
var
  destDir, line, pathStr: string;
  destIsTrash, hasAlt, hasCtrl, hasShift: Boolean;
  lines: TList<string>;
  paths: array of string;
  i: Int32;
begin
  Result := False;
  ClearDropHighlights();

  if not ResolveDropTarget(AX, AY, destDir, destIsTrash, False) then
    Exit(False);

  SetLength(paths, 0);
  lines := SplitLines(AData);
  try
    for i := 0 to lines.Count - 1 do
    begin
      line := Trim(lines[i]);
      if (line = '') or (line[0] = Ord('#')) then Continue;
      if StartsStr('file://', LowerCase(line)) then
        pathStr := UriToPath(line)
      else if line[0] = Ord('/') then
        pathStr := line
      else
        pathStr := '';

      if pathStr <> '' then
      begin
        SetLength(paths, Length(paths) + 1);
        paths[High(paths)] := pathStr;
      end;
    end;
  finally
    lines.Free();
  end;

  if Length(paths) = 0 then Exit(False);

  hasShift := (AState and FT_KEY_MOD_SHIFT) <> 0;
  hasCtrl := (AState and FT_KEY_MOD_CONTROL) <> 0;
  hasAlt := (AState and FT_KEY_MOD_ALT) <> 0;

  if (not destIsTrash) and (hasAlt or (AAction = ftdaAsk)) and (FDndAskMenu <> nil) then
  begin
    SetLength(FPendingAskSources, Length(paths));
    for i := 0 to High(paths) do
      FPendingAskSources[i] := paths[i];
    FPendingAskDestDir := destDir;

    FDndAskMenu.Clear();
    FDndAskMenu.AddItem('Move Here', @HandleDndAskMove);
    FDndAskMenu.AddItem('Copy Here', @HandleDndAskCopy);
    FDndAskMenu.AddItem('Create Symlink', @HandleDndAskLink);
    FDndAskMenu.AddSeparator();
    FDndAskMenu.AddItem('Cancel', nil);
    FDndAskMenu.Show(AX, AY);
    Exit(True);
  end;

  if hasCtrl and hasShift then AAction := ftdaLink
  else if hasCtrl then AAction := ftdaCopy
  else if hasShift then AAction := ftdaMove
  else if not destIsTrash then
  begin
    if AreSameFilesystem(paths[0], destDir) then
      AAction := ftdaMove
    else
      AAction := ftdaCopy;
  end;

  Result := ExecuteFileTransfer(paths, destDir, AAction, destIsTrash);
end;

procedure TFileSamaWindow.HandleDndAskMove(Sender: TObject);
begin
  ExecuteFileTransfer(FPendingAskSources, FPendingAskDestDir, ftdaMove, False);
  SetLength(FPendingAskSources, 0);
  FPendingAskDestDir := '';
end;

procedure TFileSamaWindow.HandleDndAskCopy(Sender: TObject);
begin
  ExecuteFileTransfer(FPendingAskSources, FPendingAskDestDir, ftdaCopy, False);
  SetLength(FPendingAskSources, 0);
  FPendingAskDestDir := '';
end;

procedure TFileSamaWindow.HandleDndAskLink(Sender: TObject);
begin
  ExecuteFileTransfer(FPendingAskSources, FPendingAskDestDir, ftdaLink, False);
  SetLength(FPendingAskSources, 0);
  FPendingAskDestDir := '';
end;

end.
