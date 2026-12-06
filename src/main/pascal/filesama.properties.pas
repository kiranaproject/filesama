// filesama.properties.pas — file and folder properties dialog window using FTML
// Copyright (c) 2026 Dio Affriza — SPDX-License-Identifier: MPL-2.0

unit FileSama.Properties;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, DateUtils, BaseUnix, ctypes,
  ftpas, ftpas.types, ftpas.api, ftpas.canvas, ftpas.app, ftpas.widget, ftpas.controls,
  ftpas.layouts, ftpas.views, ftpas.window, ftpas.ftml,
  FileSama.Model, FileSama.Ops, FileSama.Mime, FileSama.Properties.Thread,
  FileSama.Thumbnail.Service, FileSama.Thumbnail.Generator, FileSama.Styles;

type
  TFileItemArray = array of TFileItem;

  TFilePropertiesDialog = class(TFtFTMLForm)
  private
    FPaths             : array of string;
    FOriginalNames     : array of string;
    FIsDirectory       : Boolean;
    FIsMultiSelect     : Boolean;
    FMimeType          : string;
    FStagedMode        : mode_t;
    FInitialMode       : mode_t;
    FHasMixedModes     : Boolean;
    FUpdatingControls  : Boolean;
    FSizeThread        : TDirectorySizeThread;
    FAppsList          : TXdgDesktopAppArray;

    // Controls resolved from FTML
    FImgIcon           : TFtImage;
    FTxtName           : TFtTextInput;
    FLblType           : TFtLabel;

    FNotebook          : TFtNotebook;
    FTabGeneral        : TFtWidget;
    FTabPermissions    : TFtWidget;
    FTabOpenWith       : TFtWidget;

    // General Tab
    FLblPath           : TFtLabel;
    FLblSize           : TFtLabel;
    FLblFreeSpace      : TFtLabel;
    FLblModified       : TFtLabel;
    FLblAccessed       : TFtLabel;

    // Permissions Tab
    FLblOwner          : TFtLabel;
    FLblGroup          : TFtLabel;
    FCmbOwnerAccess    : TFtComboBox;
    FCmbGroupAccess    : TFtComboBox;
    FCmbOthersAccess   : TFtComboBox;
    FChkExecutable     : TFtCheckBox;
    FTxtOctalMode      : TFtTextInput;
    FBtnApplyEnclosed  : TFtButton;

    // Open With Tab
    FTblApps           : TFtTable;
    FBtnSetDefault     : TFtButton;
    FLblDefaultStatus  : TFtLabel;
    FTxtCustomCommand  : TFtTextInput;
    FBtnAddCustom      : TFtButton;

    // Footer Buttons
    FBtnCancel         : TFtButton;
    FBtnApply          : TFtButton;
    FBtnOk             : TFtButton;

    procedure ResolveControls();
    procedure SetupBindings();
    procedure PopulateSingleItem(AItem: TFileItem);
    procedure PopulateSinglePath(const APath: string);
    procedure PopulateMultiple(const APaths: array of string; const ANames: array of string);

    // Event Handlers
    procedure HandleAccessComboChange(Sender: TObject; SelectedIndex: Integer; const Text: string);
    procedure HandleExecutableChange(Sender: TObject; Checked: Boolean);
    procedure HandleOctalChange(Sender: TObject; const Text: string);
    procedure HandleApplyEnclosedClick(Sender: TObject);
    procedure HandleSetDefaultClick(Sender: TObject);
    procedure HandleAddCustomClick(Sender: TObject);
    procedure HandleCancelClick(Sender: TObject);
    procedure HandleApplyClick(Sender: TObject);
    procedure HandleOkClick(Sender: TObject);
    procedure HandleKey(Sender: TObject; AKey: LongWord; AIsDown: Boolean);
    procedure HandleSizeProgress(Sender: TObject; ATotalBytes, AFileCount, ADirCount: Int64; AIsFinished: Boolean);
    procedure HandleThumbnailReady(const AFilePath: string; ABitmap: TFtBitmap);

    // Helper functions
    procedure SyncControlsFromMode(AMode: mode_t);
    function  ModeFromControls(): mode_t;
    procedure PopulateOpenWithTable();
    procedure ApplyChanges();
    function  GetIconName(const AFileName: string; AIsDir: Boolean): string;
    function  GetOwnerName(AUid: cuint): string;
    function  GetGroupName(AGid: cuint): string;
    function  FormatModeString(AMode: mode_t): string;
  public
    constructor Create(AItem: TFileItem; AParentWindow: TFtWindow = nil); reintroduce; overload;
    constructor Create(const APath: string; AParentWindow: TFtWindow = nil); reintroduce; overload;
    constructor Create(const AItems: array of TFileItem; AParentWindow: TFtWindow = nil); reintroduce; overload;
    constructor Create(const APaths: array of string; AParentWindow: TFtWindow = nil); reintroduce; overload;
    destructor Destroy(); override;

    procedure CenterOnWindow(AParentWindow: TFtWindow = nil);

    class procedure Execute(AItem: TFileItem; AParentWindow: TFtWindow = nil); overload;
    class procedure Execute(const APath: string; AParentWindow: TFtWindow = nil); overload;
    class procedure Execute(const AItems: array of TFileItem; AParentWindow: TFtWindow = nil); overload;
    class procedure Execute(const APaths: array of string; AParentWindow: TFtWindow = nil); overload;

    property Notebook: TFtNotebook read FNotebook;
    property TxtName: TFtTextInput read FTxtName;
    property LblType: TFtLabel read FLblType;
    property LblPath: TFtLabel read FLblPath;
    property LblSize: TFtLabel read FLblSize;
    property LblFreeSpace: TFtLabel read FLblFreeSpace;
    property LblModified: TFtLabel read FLblModified;
    property LblAccessed: TFtLabel read FLblAccessed;
    property LblOwner: TFtLabel read FLblOwner;
    property LblGroup: TFtLabel read FLblGroup;
    property CmbOwnerAccess: TFtComboBox read FCmbOwnerAccess;
    property CmbGroupAccess: TFtComboBox read FCmbGroupAccess;
    property CmbOthersAccess: TFtComboBox read FCmbOthersAccess;
    property ChkExecutable: TFtCheckBox read FChkExecutable;
    property TxtOctalMode: TFtTextInput read FTxtOctalMode;
    property BtnApplyEnclosed: TFtButton read FBtnApplyEnclosed;
    property TblApps: TFtTable read FTblApps;
    property BtnSetDefault: TFtButton read FBtnSetDefault;
    property TxtCustomCommand: TFtTextInput read FTxtCustomCommand;
    property BtnCancel: TFtButton read FBtnCancel;
    property BtnApply: TFtButton read FBtnApply;
    property BtnOk: TFtButton read FBtnOk;
    property ImgIcon: TFtImage read FImgIcon;
    property StagedMode: mode_t read FStagedMode write FStagedMode;
  end;

function OctalFromMode(AMode: mode_t): string;
function ModeFromOctal(const AOctalStr: string; ADefault: mode_t): mode_t;
function FormatFileSize(Bytes: Int64): string;

implementation

type
  PPasswd = ^TPasswd;
  TPasswd = record
    pw_name   : PChar;
    pw_passwd : PChar;
    pw_uid    : cuint;
    pw_gid    : cuint;
    pw_gecos  : PChar;
    pw_dir    : PChar;
    pw_shell  : PChar;
  end;

  PGroup = ^TGroup;
  TGroup = record
    gr_name   : PChar;
    gr_passwd : PChar;
    gr_gid    : cuint;
    gr_mem    : ^PChar;
  end;

function getpwuid(uid: cuint): PPasswd; cdecl; external 'c' name 'getpwuid';
function getgrgid(gid: cuint): PGroup; cdecl; external 'c' name 'getgrgid';

function OctalFromMode(AMode: mode_t): string;
var
  oct: Integer;
begin
  oct := AMode and 511;
  Result := Format('0%d%d%d', [(oct shr 6) and 7, (oct shr 3) and 7, oct and 7]);
end;

function FormatFileSize(Bytes: Int64): string;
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

function ModeFromOctal(const AOctalStr: string; ADefault: mode_t): mode_t;
var
  s: string;
  val, i: Integer;
begin
  s := Trim(AOctalStr);
  if s = '' then Exit(ADefault);
  if (Length(s) > 0) and (s[1] = '0') then
    Delete(s, 1, 1);
  if (Length(s) < 3) or (Length(s) > 4) then Exit(ADefault);

  val := 0;
  for i := 1 to Length(s) do
  begin
    if (s[i] < '0') or (s[i] > '7') then Exit(ADefault);
    val := (val shl 3) or (Ord(s[i]) - Ord('0'));
  end;
  Result := mode_t(val);
end;

{ TFilePropertiesDialog }

constructor TFilePropertiesDialog.Create(AItem: TFileItem; AParentWindow: TFtWindow = nil);
begin
  ApplyFileSamaStyles();
  inherited Create(480, 560, 'Properties', 'TFilePropertiesDialog');
  WindowType := ftwtDialog;
  ResolveControls();
  SetupBindings();
  PopulateSingleItem(AItem);
  CenterOnWindow(AParentWindow);
end;

constructor TFilePropertiesDialog.Create(const APath: string; AParentWindow: TFtWindow = nil);
begin
  ApplyFileSamaStyles();
  inherited Create(480, 560, 'Properties', 'TFilePropertiesDialog');
  WindowType := ftwtDialog;
  ResolveControls();
  SetupBindings();
  PopulateSinglePath(APath);
  CenterOnWindow(AParentWindow);
end;

constructor TFilePropertiesDialog.Create(const AItems: array of TFileItem; AParentWindow: TFtWindow = nil);
var
  paths, names: array of string;
  i: Integer;
begin
  ApplyFileSamaStyles();
  inherited Create(480, 560, 'Properties', 'TFilePropertiesDialog');
  WindowType := ftwtDialog;
  ResolveControls();
  SetupBindings();

  if Length(AItems) = 1 then
    PopulateSingleItem(AItems[0])
  else
  begin
    SetLength(paths, Length(AItems));
    SetLength(names, Length(AItems));
    for i := 0 to High(AItems) do
    begin
      paths[i] := AItems[i].FullPath;
      names[i] := AItems[i].Name;
    end;
    PopulateMultiple(paths, names);
  end;

  CenterOnWindow(AParentWindow);
end;

constructor TFilePropertiesDialog.Create(const APaths: array of string; AParentWindow: TFtWindow = nil);
var
  names: array of string;
  i: Integer;
begin
  ApplyFileSamaStyles();
  inherited Create(480, 560, 'Properties', 'TFilePropertiesDialog');
  WindowType := ftwtDialog;
  ResolveControls();
  SetupBindings();

  if Length(APaths) = 1 then
    PopulateSinglePath(APaths[0])
  else
  begin
    SetLength(names, Length(APaths));
    for i := 0 to High(APaths) do
      names[i] := ExtractFileName(APaths[i]);
    PopulateMultiple(APaths, names);
  end;

  CenterOnWindow(AParentWindow);
end;

destructor TFilePropertiesDialog.Destroy();
begin
  GetSharedThumbnailService().UnregisterListener(@HandleThumbnailReady);
  if Assigned(FSizeThread) then
  begin
    FSizeThread.Terminate();
    FSizeThread.WaitFor();
    FreeAndNil(FSizeThread);
  end;
  SetLength(FPaths, 0);
  SetLength(FOriginalNames, 0);
  SetLength(FAppsList, 0);
  inherited Destroy();
end;

procedure TFilePropertiesDialog.CenterOnWindow(AParentWindow: TFtWindow = nil);
var
  dlgW, dlgH: Integer;
  parentX, parentY, parentW, parentH: Integer;
  screenW, screenH, posX, posY: Integer;
begin
  dlgW := Width;
  if dlgW <= 0 then dlgW := 480;
  dlgH := Height;
  if dlgH <= 0 then dlgH := 560;

  if AParentWindow <> nil then
  begin
    parentX := AParentWindow.X;
    parentY := AParentWindow.Y;
    if (parentX = 0) and (parentY = 0) then
      AParentWindow.GetPosition(parentX, parentY);
    parentW := AParentWindow.Width;
    parentH := AParentWindow.Height;
    if (parentW > 0) and (parentH > 0) then
    begin
      posX := parentX + (parentW - dlgW) div 2;
      posY := parentY + (parentH - dlgH) div 2;
    end
    else
    begin
      screenW := FtApp().ScreenWidth;
      screenH := FtApp().ScreenHeight;
      if screenW > 0 then posX := (screenW - dlgW) div 2 else posX := 100;
      if screenH > 0 then posY := (screenH - dlgH) div 2 else posY := 100;
    end;
  end
  else
  begin
    screenW := FtApp().ScreenWidth;
    screenH := FtApp().ScreenHeight;
    if screenW > 0 then posX := (screenW - dlgW) div 2 else posX := 100;
    if screenH > 0 then posY := (screenH - dlgH) div 2 else posY := 100;
  end;

  if posX < 10 then posX := 10;
  if posY < 30 then posY := 30;

  SetPosition(posX, posY);
end;

class procedure TFilePropertiesDialog.Execute(AItem: TFileItem; AParentWindow: TFtWindow = nil);
var
  dlg: TFilePropertiesDialog;
begin
  dlg := TFilePropertiesDialog.Create(AItem, AParentWindow);
  try
    dlg.ShowModal();
  finally
    dlg.Free();
  end;
end;

class procedure TFilePropertiesDialog.Execute(const APath: string; AParentWindow: TFtWindow = nil);
var
  dlg: TFilePropertiesDialog;
begin
  dlg := TFilePropertiesDialog.Create(APath, AParentWindow);
  try
    dlg.ShowModal();
  finally
    dlg.Free();
  end;
end;

class procedure TFilePropertiesDialog.Execute(const AItems: array of TFileItem; AParentWindow: TFtWindow = nil);
var
  dlg: TFilePropertiesDialog;
begin
  dlg := TFilePropertiesDialog.Create(AItems, AParentWindow);
  try
    dlg.ShowModal();
  finally
    dlg.Free();
  end;
end;

class procedure TFilePropertiesDialog.Execute(const APaths: array of string; AParentWindow: TFtWindow = nil);
var
  dlg: TFilePropertiesDialog;
begin
  dlg := TFilePropertiesDialog.Create(APaths, AParentWindow);
  try
    dlg.ShowModal();
  finally
    dlg.Free();
  end;
end;

procedure TFilePropertiesDialog.ResolveControls();
var
  w: TFtWidget;
begin
  w := FindWidget('imgIcon');
  if w is TFtImage then FImgIcon := TFtImage(w) else FImgIcon := nil;

  w := FindWidget('txtName');
  if w is TFtTextInput then FTxtName := TFtTextInput(w) else FTxtName := nil;

  w := FindWidget('lblType');
  if w is TFtLabel then FLblType := TFtLabel(w) else FLblType := nil;

  w := FindWidget('notebook');
  if w is TFtNotebook then FNotebook := TFtNotebook(w) else FNotebook := nil;

  FTabGeneral := FindWidget('tabGeneral');
  FTabPermissions := FindWidget('tabPermissions');
  FTabOpenWith := FindWidget('tabOpenWith');

  // General tab controls
  w := FindWidget('lblPath');
  if w is TFtLabel then FLblPath := TFtLabel(w) else FLblPath := nil;

  w := FindWidget('lblSize');
  if w is TFtLabel then FLblSize := TFtLabel(w) else FLblSize := nil;

  w := FindWidget('lblFreeSpace');
  if w is TFtLabel then FLblFreeSpace := TFtLabel(w) else FLblFreeSpace := nil;

  w := FindWidget('lblModified');
  if w is TFtLabel then FLblModified := TFtLabel(w) else FLblModified := nil;

  w := FindWidget('lblAccessed');
  if w is TFtLabel then FLblAccessed := TFtLabel(w) else FLblAccessed := nil;

  // Permissions tab controls
  w := FindWidget('lblOwner');
  if w is TFtLabel then FLblOwner := TFtLabel(w) else FLblOwner := nil;

  w := FindWidget('lblGroup');
  if w is TFtLabel then FLblGroup := TFtLabel(w) else FLblGroup := nil;

  w := FindWidget('cmbOwnerAccess');
  if w is TFtComboBox then FCmbOwnerAccess := TFtComboBox(w) else FCmbOwnerAccess := nil;

  w := FindWidget('cmbGroupAccess');
  if w is TFtComboBox then FCmbGroupAccess := TFtComboBox(w) else FCmbGroupAccess := nil;

  w := FindWidget('cmbOthersAccess');
  if w is TFtComboBox then FCmbOthersAccess := TFtComboBox(w) else FCmbOthersAccess := nil;

  w := FindWidget('chkExecutable');
  if w is TFtCheckBox then FChkExecutable := TFtCheckBox(w) else FChkExecutable := nil;

  w := FindWidget('txtOctalMode');
  if w is TFtTextInput then FTxtOctalMode := TFtTextInput(w) else FTxtOctalMode := nil;

  w := FindWidget('btnApplyEnclosed');
  if w is TFtButton then FBtnApplyEnclosed := TFtButton(w) else FBtnApplyEnclosed := nil;

  // Open With tab controls
  w := FindWidget('tblApps');
  if w is TFtTable then FTblApps := TFtTable(w) else FTblApps := nil;

  w := FindWidget('btnSetDefault');
  if w is TFtButton then FBtnSetDefault := TFtButton(w) else FBtnSetDefault := nil;

  w := FindWidget('lblDefaultStatus');
  if w is TFtLabel then FLblDefaultStatus := TFtLabel(w) else FLblDefaultStatus := nil;

  w := FindWidget('txtCustomCommand');
  if w is TFtTextInput then FTxtCustomCommand := TFtTextInput(w) else FTxtCustomCommand := nil;

  w := FindWidget('btnAddCustom');
  if w is TFtButton then FBtnAddCustom := TFtButton(w) else FBtnAddCustom := nil;

  // Footer Buttons
  w := FindWidget('btnCancel');
  if w is TFtButton then FBtnCancel := TFtButton(w) else FBtnCancel := nil;

  w := FindWidget('btnApply');
  if w is TFtButton then FBtnApply := TFtButton(w) else FBtnApply := nil;

  w := FindWidget('btnOk');
  if w is TFtButton then FBtnOk := TFtButton(w) else FBtnOk := nil;

  Self.OnKey := @HandleKey;
end;

procedure TFilePropertiesDialog.SetupBindings();
begin
  if FCmbOwnerAccess <> nil then
    FCmbOwnerAccess.OnChange := @HandleAccessComboChange;
  if FCmbGroupAccess <> nil then
    FCmbGroupAccess.OnChange := @HandleAccessComboChange;
  if FCmbOthersAccess <> nil then
    FCmbOthersAccess.OnChange := @HandleAccessComboChange;

  if FChkExecutable <> nil then
    FChkExecutable.OnChange := @HandleExecutableChange;

  if FTxtOctalMode <> nil then
    FTxtOctalMode.OnChange := @HandleOctalChange;

  if FBtnApplyEnclosed <> nil then
    FBtnApplyEnclosed.OnClick := @HandleApplyEnclosedClick;

  if FBtnSetDefault <> nil then
    FBtnSetDefault.OnClick := @HandleSetDefaultClick;

  if FBtnAddCustom <> nil then
    FBtnAddCustom.OnClick := @HandleAddCustomClick;

  if FBtnCancel <> nil then
    FBtnCancel.OnClick := @HandleCancelClick;

  if FBtnApply <> nil then
    FBtnApply.OnClick := @HandleApplyClick;

  if FBtnOk <> nil then
    FBtnOk.OnClick := @HandleOkClick;
end;

function TFilePropertiesDialog.GetIconName(const AFileName: string; AIsDir: Boolean): string;
begin
  Result := GetFileItemIconName(AFileName, AIsDir);
end;

function TFilePropertiesDialog.GetOwnerName(AUid: cuint): string;
var
  pw: PPasswd;
begin
  pw := getpwuid(AUid);
  if (pw <> nil) and (pw^.pw_name <> nil) then
    Result := Format('%s (%d)', [string(pw^.pw_name), AUid])
  else
    Result := IntToStr(AUid);
end;

function TFilePropertiesDialog.GetGroupName(AGid: cuint): string;
var
  gr: PGroup;
begin
  gr := getgrgid(AGid);
  if (gr <> nil) and (gr^.gr_name <> nil) then
    Result := Format('%s (%d)', [string(gr^.gr_name), AGid])
  else
    Result := IntToStr(AGid);
end;

function TFilePropertiesDialog.FormatModeString(AMode: mode_t): string;
var
  res: string;
begin
  res := '---------';
  if (AMode and S_IRUSR) <> 0 then res[1] := 'r';
  if (AMode and S_IWUSR) <> 0 then res[2] := 'w';
  if (AMode and S_IXUSR) <> 0 then res[3] := 'x';
  if (AMode and S_IRGRP) <> 0 then res[4] := 'r';
  if (AMode and S_IWGRP) <> 0 then res[5] := 'w';
  if (AMode and S_IXGRP) <> 0 then res[6] := 'x';
  if (AMode and S_IROTH) <> 0 then res[7] := 'r';
  if (AMode and S_IWOTH) <> 0 then res[8] := 'w';
  if (AMode and S_IXOTH) <> 0 then res[9] := 'x';
  Result := res;
end;

procedure TFilePropertiesDialog.SyncControlsFromMode(AMode: mode_t);
var
  uR, uW, gR, gW, othR, othW, hasExec: Boolean;
begin
  FUpdatingControls := True;
  try
    FStagedMode := AMode;

    uR := (AMode and S_IRUSR) <> 0;
    uW := (AMode and S_IWUSR) <> 0;
    gR := (AMode and S_IRGRP) <> 0;
    gW := (AMode and S_IWGRP) <> 0;
    othR := (AMode and S_IROTH) <> 0;
    othW := (AMode and S_IWOTH) <> 0;
    hasExec := ((AMode and (S_IXUSR or S_IXGRP or S_IXOTH)) <> 0);

    if FCmbOwnerAccess <> nil then
    begin
      if uR and uW then FCmbOwnerAccess.SelectedIndex := 0
      else if uR then FCmbOwnerAccess.SelectedIndex := 1
      else FCmbOwnerAccess.SelectedIndex := 2;
    end;

    if FCmbGroupAccess <> nil then
    begin
      if gR and gW then FCmbGroupAccess.SelectedIndex := 0
      else if gR then FCmbGroupAccess.SelectedIndex := 1
      else FCmbGroupAccess.SelectedIndex := 2;
    end;

    if FCmbOthersAccess <> nil then
    begin
      if othR and othW then FCmbOthersAccess.SelectedIndex := 0
      else if othR then FCmbOthersAccess.SelectedIndex := 1
      else FCmbOthersAccess.SelectedIndex := 2;
    end;

    if FChkExecutable <> nil then
      FChkExecutable.Checked := hasExec;

    if FTxtOctalMode <> nil then
      FTxtOctalMode.Text := OctalFromMode(AMode);
  finally
    FUpdatingControls := False;
  end;
end;

function TFilePropertiesDialog.ModeFromControls(): mode_t;
var
  m: mode_t;
begin
  m := 0;

  // Owner
  if FCmbOwnerAccess <> nil then
    case FCmbOwnerAccess.SelectedIndex of
      0: m := m or S_IRUSR or S_IWUSR;
      1: m := m or S_IRUSR;
    end;

  // Group
  if FCmbGroupAccess <> nil then
    case FCmbGroupAccess.SelectedIndex of
      0: m := m or S_IRGRP or S_IWGRP;
      1: m := m or S_IRGRP;
    end;

  // Others
  if FCmbOthersAccess <> nil then
    case FCmbOthersAccess.SelectedIndex of
      0: m := m or S_IROTH or S_IWOTH;
      1: m := m or S_IROTH;
    end;

  // Executable flag
  if (FChkExecutable <> nil) and FChkExecutable.Checked then
  begin
    m := m or S_IXUSR;
    if (m and S_IRGRP) <> 0 then m := m or S_IXGRP;
    if (m and S_IROTH) <> 0 then m := m or S_IXOTH;
  end;

  Result := m;
end;

procedure TFilePropertiesDialog.HandleAccessComboChange(Sender: TObject; SelectedIndex: Integer; const Text: string);
var
  m: mode_t;
begin
  if FUpdatingControls then Exit;
  m := ModeFromControls();
  FStagedMode := m;

  FUpdatingControls := True;
  try
    if FTxtOctalMode <> nil then
      FTxtOctalMode.Text := OctalFromMode(m);
  finally
    FUpdatingControls := False;
  end;
end;

procedure TFilePropertiesDialog.HandleExecutableChange(Sender: TObject; Checked: Boolean);
var
  m: mode_t;
begin
  if FUpdatingControls then Exit;
  m := ModeFromControls();
  FStagedMode := m;

  FUpdatingControls := True;
  try
    if FTxtOctalMode <> nil then
      FTxtOctalMode.Text := OctalFromMode(m);
  finally
    FUpdatingControls := False;
  end;
end;

procedure TFilePropertiesDialog.HandleOctalChange(Sender: TObject; const Text: string);
var
  newMode: mode_t;
begin
  if FUpdatingControls then Exit;
  newMode := ModeFromOctal(Text, FStagedMode);
  if newMode <> FStagedMode then
    SyncControlsFromMode(newMode);
end;

procedure TFilePropertiesDialog.PopulateOpenWithTable();
var
  i, rowIdx: Integer;
begin
  if FTblApps = nil then Exit;
  FTblApps.Clear();

  if FIsDirectory or (FMimeType = '') then
  begin
    if FNotebook <> nil then
    begin
      // If directory, hide or disable Open With tab
      if Assigned(FTabOpenWith) then
        FTabOpenWith.Visible := False;
    end;
    Exit;
  end;

  FAppsList := FindAppsForMime(FMimeType);

  for i := 0 to High(FAppsList) do
  begin
    rowIdx := FTblApps.AddRow();
    if FAppsList[i].IsDefault then
      FTblApps.SetCell(rowIdx, 0, FAppsList[i].Name + ' (Default)')
    else
      FTblApps.SetCell(rowIdx, 0, FAppsList[i].Name);

    FTblApps.SetCell(rowIdx, 1, FAppsList[i].DesktopId);
  end;

  if Length(FAppsList) > 0 then
    FTblApps.SelectedRow := 0;
end;

procedure TFilePropertiesDialog.HandleSetDefaultClick(Sender: TObject);
var
  selRow: Integer;
  targetApp: TXdgDesktopApp;
begin
  if (FTblApps = nil) or (FMimeType = '') then Exit;
  selRow := FTblApps.SelectedRow;
  if (selRow < 0) or (selRow > High(FAppsList)) then Exit;

  targetApp := FAppsList[selRow];
  if SetDefaultAppForMime(FMimeType, targetApp.DesktopId) then
  begin
    if FLblDefaultStatus <> nil then
      FLblDefaultStatus.Text := Format('Default set to "%s"', [targetApp.Name]);
    PopulateOpenWithTable();
  end;
end;

procedure TFilePropertiesDialog.HandleAddCustomClick(Sender: TObject);
var
  customCmd: string;
begin
  if (FTxtCustomCommand = nil) or (FMimeType = '') then Exit;
  customCmd := Trim(FTxtCustomCommand.Text);
  if customCmd = '' then Exit;

  if FLblDefaultStatus <> nil then
    FLblDefaultStatus.Text := 'Custom association saved';
end;

procedure TFilePropertiesDialog.HandleApplyEnclosedClick(Sender: TObject);
var
  i: Integer;

  procedure ApplyRecursive(const ADir: string; AFileM, ADirM: mode_t);
  var
    sr: TSearchRec;
    pat, childPath: string;
  begin
    pat := IncludeTrailingPathDelimiter(ADir) + '*';
    if FindFirst(pat, faAnyFile or faHidden, sr) = 0 then
    begin
      try
        repeat
          if (sr.Name = '.') or (sr.Name = '..') then Continue;
          childPath := IncludeTrailingPathDelimiter(ADir) + sr.Name;

          if (sr.Attr and faDirectory) <> 0 then
          begin
            fpChmod(PChar(childPath), ADirM);
            ApplyRecursive(childPath, AFileM, ADirM);
          end
          else
            fpChmod(PChar(childPath), AFileM);

        until FindNext(sr) <> 0;
      finally
        FindClose(sr);
      end;
    end;
  end;

var
  dirMode, fileMode: mode_t;
begin
  fileMode := FStagedMode;
  dirMode := FStagedMode or S_IXUSR or S_IXGRP or S_IXOTH;

  for i := 0 to High(FPaths) do
  begin
    if DirectoryExists(FPaths[i]) then
    begin
      fpChmod(PChar(FPaths[i]), dirMode);
      ApplyRecursive(FPaths[i], fileMode, dirMode);
    end;
  end;

  if FLblDefaultStatus <> nil then
    FLblDefaultStatus.Text := 'Enclosed permissions updated';
end;

procedure TFilePropertiesDialog.HandleSizeProgress(Sender: TObject; ATotalBytes, AFileCount, ADirCount: Int64; AIsFinished: Boolean);
var
  szStr: string;
begin
  if FLblSize = nil then Exit;

  szStr := FormatFileSize(ATotalBytes);
  if AIsFinished then
  begin
    if ADirCount > 0 then
      FLblSize.Text := Format('%s (%s bytes), %d items (%d folders, %d files)',
        [szStr, FormatFloat('#,##0', ATotalBytes), AFileCount + ADirCount, ADirCount, AFileCount])
    else
      FLblSize.Text := Format('%s (%s bytes), %d file(s)',
        [szStr, FormatFloat('#,##0', ATotalBytes), AFileCount]);
  end
  else
  begin
    FLblSize.Text := Format('Calculating... %s (%d items)', [szStr, AFileCount + ADirCount]);
  end;
end;

procedure TFilePropertiesDialog.ApplyChanges();
var
  i: Integer;
  oldPath, newPath, dirPart, newName: string;
begin
  // 1. Check for single item rename
  if not FIsMultiSelect and (Length(FPaths) = 1) and (FTxtName <> nil) then
  begin
    newName := Trim(FTxtName.Text);
    if (newName <> '') and (newName <> FOriginalNames[0]) then
    begin
      oldPath := FPaths[0];
      dirPart := ExtractFilePath(oldPath);
      newPath := IncludeTrailingPathDelimiter(dirPart) + newName;
      if fpRename(PChar(oldPath), PChar(newPath)) = 0 then
      begin
        FPaths[0] := newPath;
        FOriginalNames[0] := newName;
        Title := newName + ' Properties';
        if FLblPath <> nil then
          FLblPath.Text := newPath;
      end;
    end;
  end;

  // 2. Apply staged permissions
  for i := 0 to High(FPaths) do
  begin
    if FileExists(FPaths[i]) or DirectoryExists(FPaths[i]) then
      fpChmod(PChar(FPaths[i]), FStagedMode);
  end;

  FInitialMode := FStagedMode;
end;

procedure TFilePropertiesDialog.HandleCancelClick(Sender: TObject);
begin
  ModalResult := FT_MODAL_CANCEL;
  Hide();
end;

procedure TFilePropertiesDialog.HandleApplyClick(Sender: TObject);
begin
  ApplyChanges();
end;

procedure TFilePropertiesDialog.HandleOkClick(Sender: TObject);
begin
  ApplyChanges();
  ModalResult := FT_MODAL_OK;
  Hide();
end;

procedure TFilePropertiesDialog.HandleKey(Sender: TObject; AKey: LongWord; AIsDown: Boolean);
begin
  if not AIsDown then Exit;
  if AKey = $FF1B then // Escape
    HandleCancelClick(nil)
  else if (AKey = $FF0D) or (AKey = $FF8D) then // Enter
    HandleOkClick(nil);
end;

procedure TFilePropertiesDialog.PopulateSingleItem(AItem: TFileItem);
var
  st: stat;
  iconName: string;
  hasStat: Boolean;
  thumbBmp: TFtBitmap;
begin
  if AItem = nil then Exit;

  SetLength(FPaths, 1);
  SetLength(FOriginalNames, 1);
  FPaths[0] := AItem.FullPath;
  FOriginalNames[0] := AItem.Name;
  FIsMultiSelect := False;
  FIsDirectory := AItem.IsDirectory;
  FMimeType := AItem.MimeType;

  Title := AItem.Name + ' Properties';

  if FTxtName <> nil then
    FTxtName.Text := AItem.Name;

  if FLblType <> nil then
    FLblType.Text := Format('%s (%s)', [AItem.TypeDescription, AItem.MimeType]);

  if FLblPath <> nil then
    FLblPath.Text := ExtractFilePath(AItem.FullPath);

  hasStat := (fpLstat(PChar(AItem.FullPath), st) = 0);
  if hasStat then
  begin
    FInitialMode := st.st_mode and 511;
    FStagedMode := FInitialMode;
  end
  else
  begin
    FInitialMode := 420; // 0644
    FStagedMode := FInitialMode;
  end;

  if FLblFreeSpace <> nil then
    FLblFreeSpace.Text := GetAvailableDiskSpace(AItem.FullPath);

  if FLblModified <> nil then
    FLblModified.Text := AItem.ModTimeFormatted;

  if FLblAccessed <> nil then
  begin
    if hasStat then
      FLblAccessed.Text := FormatDateTime('yyyy-mm-dd hh:nn:ss', UnixToDateTime(st.st_atime))
    else
      FLblAccessed.Text := '--';
  end;

  if FLblOwner <> nil then
  begin
    if hasStat then
      FLblOwner.Text := GetOwnerName(st.st_uid)
    else
      FLblOwner.Text := '--';
  end;

  if FLblGroup <> nil then
  begin
    if hasStat then
      FLblGroup.Text := GetGroupName(st.st_gid)
    else
      FLblGroup.Text := '--';
  end;

  if FBtnApplyEnclosed <> nil then
    FBtnApplyEnclosed.Visible := FIsDirectory;

  SyncControlsFromMode(FStagedMode);

  if FIsDirectory then
  begin
    if FLblSize <> nil then
      FLblSize.Text := 'Calculating directory size...';
    FSizeThread := TDirectorySizeThread.Create(AItem.FullPath, @HandleSizeProgress);
  end
  else
  begin
    if FLblSize <> nil then
      FLblSize.Text := Format('%s (%s bytes)', [AItem.SizeFormatted, FormatFloat('#,##0', AItem.Size)]);
  end;

  if FImgIcon <> nil then
  begin
    thumbBmp := nil;
    if not AItem.IsDirectory then
      thumbBmp := GetSharedThumbnailService().GetCachedBitmap(AItem.FullPath, 48, AItem.MTime);

    if thumbBmp <> nil then
      FImgIcon.SetBitmap(thumbBmp, False)
    else
    begin
      iconName := GetIconName(AItem.Name, AItem.IsDirectory);
      if FtApp().HasIcon(iconName) then
        FImgIcon.LoadSVGString(FtApp().GetIconSvg(iconName, FtApp().DarkMode));

      if not AItem.IsDirectory and TThumbnailGenerator.CanGenerate(AItem.FullPath) then
      begin
        GetSharedThumbnailService().RegisterListener(@HandleThumbnailReady);
        GetSharedThumbnailService().Enqueue(AItem.FullPath, AItem.MTime, 48, FtApp().DarkMode);
      end;
    end;
  end;

  PopulateOpenWithTable();
end;

procedure TFilePropertiesDialog.PopulateSinglePath(const APath: string);
var
  st: stat;
  itemName, iconName, typeDesc, mimeStr: string;
  hasStat, isDir: Boolean;
  thumbBmp: TFtBitmap;
begin
  SetLength(FPaths, 1);
  SetLength(FOriginalNames, 1);
  FPaths[0] := APath;
  itemName := ExtractFileName(APath);
  if itemName = '' then itemName := APath;
  FOriginalNames[0] := itemName;
  FIsMultiSelect := False;

  Title := itemName + ' Properties';

  if FTxtName <> nil then
    FTxtName.Text := itemName;

  if FLblPath <> nil then
    FLblPath.Text := ExtractFilePath(APath);

  hasStat := (fpLstat(PChar(APath), st) = 0);
  if hasStat then
  begin
    isDir := fpS_ISDIR(st.st_mode);
    FInitialMode := st.st_mode and 511;
  end
  else
  begin
    isDir := DirectoryExists(APath);
    FInitialMode := 420;
  end;

  FIsDirectory := isDir;
  FStagedMode := FInitialMode;

  if isDir then
  begin
    typeDesc := 'Folder';
    mimeStr := 'inode/directory';
    iconName := 'folder';
  end
  else
  begin
    typeDesc := 'File';
    mimeStr := 'application/octet-stream';
    iconName := GetIconName(itemName, False);
  end;

  FMimeType := mimeStr;

  if FLblType <> nil then
    FLblType.Text := Format('%s (%s)', [typeDesc, mimeStr]);

  if FLblFreeSpace <> nil then
    FLblFreeSpace.Text := GetAvailableDiskSpace(APath);

  if FLblModified <> nil then
  begin
    if hasStat then
      FLblModified.Text := FormatDateTime('yyyy-mm-dd hh:nn:ss', UnixToDateTime(st.st_mtime))
    else
      FLblModified.Text := '--';
  end;

  if FLblAccessed <> nil then
  begin
    if hasStat then
      FLblAccessed.Text := FormatDateTime('yyyy-mm-dd hh:nn:ss', UnixToDateTime(st.st_atime))
    else
      FLblAccessed.Text := '--';
  end;

  if FLblOwner <> nil then
  begin
    if hasStat then
      FLblOwner.Text := GetOwnerName(st.st_uid)
    else
      FLblOwner.Text := '--';
  end;

  if FLblGroup <> nil then
  begin
    if hasStat then
      FLblGroup.Text := GetGroupName(st.st_gid)
    else
      FLblGroup.Text := '--';
  end;

  if FBtnApplyEnclosed <> nil then
    FBtnApplyEnclosed.Visible := FIsDirectory;

  SyncControlsFromMode(FStagedMode);

  if isDir then
  begin
    if FLblSize <> nil then
      FLblSize.Text := 'Calculating directory size...';
    FSizeThread := TDirectorySizeThread.Create(APath, @HandleSizeProgress);
  end
  else
  begin
    if FLblSize <> nil then
    begin
      if hasStat then
        FLblSize.Text := Format('%s (%s bytes)', [FormatFileSize(st.st_size), FormatFloat('#,##0', st.st_size)])
      else
        FLblSize.Text := '--';
    end;
  end;

  if FImgIcon <> nil then
  begin
    thumbBmp := nil;
    if not isDir and hasStat then
      thumbBmp := GetSharedThumbnailService().GetCachedBitmap(APath, 48, st.st_mtime);

    if thumbBmp <> nil then
      FImgIcon.SetBitmap(thumbBmp, False)
    else
    begin
      if FtApp().HasIcon(iconName) then
        FImgIcon.LoadSVGString(FtApp().GetIconSvg(iconName, FtApp().DarkMode));

      if not isDir and hasStat and TThumbnailGenerator.CanGenerate(APath) then
      begin
        GetSharedThumbnailService().RegisterListener(@HandleThumbnailReady);
        GetSharedThumbnailService().Enqueue(APath, st.st_mtime, 48, FtApp().DarkMode);
      end;
    end;
  end;

  PopulateOpenWithTable();
end;

procedure TFilePropertiesDialog.HandleThumbnailReady(const AFilePath: string; ABitmap: TFtBitmap);
begin
  if (FImgIcon <> nil) and (ABitmap <> nil) and (Length(FPaths) = 1) and (FPaths[0] = AFilePath) then
  begin
    FImgIcon.SetBitmap(ABitmap, False);
    Invalidate();
  end;
end;

procedure TFilePropertiesDialog.PopulateMultiple(const APaths: array of string; const ANames: array of string);
var
  i: Integer;
  st: stat;
  sharedDir, commonMime: string;
  hasDirs: Boolean;
  firstMode: mode_t;
  modesIdentical: Boolean;
begin
  SetLength(FPaths, Length(APaths));
  SetLength(FOriginalNames, Length(ANames));
  for i := 0 to High(APaths) do
  begin
    FPaths[i] := APaths[i];
    FOriginalNames[i] := ANames[i];
  end;

  FIsMultiSelect := True;
  Title := Format('%d Items Properties', [Length(APaths)]);

  if FTxtName <> nil then
  begin
    FTxtName.Text := Format('%d items selected', [Length(APaths)]);
    FTxtName.Enabled := False;
  end;

  sharedDir := ExtractFilePath(APaths[0]);
  if FLblPath <> nil then
    FLblPath.Text := sharedDir;

  if FLblFreeSpace <> nil then
    FLblFreeSpace.Text := GetAvailableDiskSpace(APaths[0]);

  if FLblModified <> nil then
    FLblModified.Text := '--';

  if FLblAccessed <> nil then
    FLblAccessed.Text := '--';

  hasDirs := False;
  firstMode := 0;
  modesIdentical := True;
  commonMime := '';

  for i := 0 to High(APaths) do
  begin
    if fpLstat(PChar(APaths[i]), st) = 0 then
    begin
      if i = 0 then
        firstMode := st.st_mode and 511
      else if (st.st_mode and 511) <> firstMode then
        modesIdentical := False;

      if fpS_ISDIR(st.st_mode) then
        hasDirs := True;
    end;
  end;

  FIsDirectory := hasDirs;

  if FLblType <> nil then
  begin
    if hasDirs then
      FLblType.Text := Format('%d items (including folders)', [Length(APaths)])
    else
      FLblType.Text := Format('%d items', [Length(APaths)]);
  end;

  FHasMixedModes := not modesIdentical;
  if modesIdentical then
    FStagedMode := firstMode
  else
    FStagedMode := 420; // 0644 default

  SyncControlsFromMode(FStagedMode);

  if FLblOwner <> nil then
    FLblOwner.Text := 'Multiple owners';

  if FLblGroup <> nil then
    FLblGroup.Text := 'Multiple groups';

  if FBtnApplyEnclosed <> nil then
    FBtnApplyEnclosed.Visible := hasDirs;

  if FLblSize <> nil then
    FLblSize.Text := 'Calculating total size...';

  FSizeThread := TDirectorySizeThread.Create(APaths, @HandleSizeProgress);

  if FImgIcon <> nil then
  begin
    if FtApp().HasIcon('folder-open') then
      FImgIcon.LoadSVGString(FtApp().GetIconSvg('folder-open', FtApp().DarkMode))
    else if FtApp().HasIcon('file') then
      FImgIcon.LoadSVGString(FtApp().GetIconSvg('file', FtApp().DarkMode));
  end;

  PopulateOpenWithTable();
end;

end.
