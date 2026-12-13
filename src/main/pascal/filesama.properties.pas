// filesama.properties.pas — file and folder properties dialog window using FTML
// Copyright (c) 2026 Dio Affriza — SPDX-License-Identifier: MPL-2.0

unit FileSama.Properties;

interface

uses
  Classes, SysUtils, DateUtils, Generics.Collections, IO.Files,
  Floria.DynLib, Floria.Toolkit, Floria.Toolkit.Types, Floria.Toolkit.FTML,
  FileSama.Res, FileSama.Model, FileSama.Ops, FileSama.Mime, FileSama.Properties.Thread,
  FileSama.Thumbnail.Service, FileSama.Thumbnail.Generator, FileSama.Styles;

type
  TFileItemArray = array of TFileItem;

  TFilePropertiesInitKind = (fpkSinglePath, fpkSingleItem, fpkMultipleItems, fpkMultiplePaths);

  TFilePropertiesDialog = class(TFtFTMLForm)
  private
    FInitKind          : TFilePropertiesInitKind;
    FInitItem          : TFileItem;
    FInitPath          : string;
    FInitItems         : array of TFileItem;
    FInitPaths         : array of string;
    FParentWin         : TFtWindow;

    FPaths             : array of string;
    FOriginalNames     : array of string;
    FIsDirectory       : Boolean;
    FIsMultiSelect     : Boolean;
    FMimeType          : string;
    FStagedMode        : UInt32;
    FInitialMode       : UInt32;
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
    procedure HandleAccessComboChange(Sender: TObject; SelectedIndex: Int32; const Text: string);
    procedure HandleExecutableChange(Sender: TObject; Checked: Boolean);
    procedure HandleOctalChange(Sender: TObject; const Text: string);
    procedure HandleApplyEnclosedClick(Sender: TObject);
    procedure HandleSetDefaultClick(Sender: TObject);
    procedure HandleAddCustomClick(Sender: TObject);
    procedure HandleCancelClick(Sender: TObject);
    procedure HandleApplyClick(Sender: TObject);
    procedure HandleOkClick(Sender: TObject);
    procedure HandleKey(Sender: TObject; AKey: UInt32; AIsDown: Boolean);
    procedure HandleSizeProgress(Sender: TObject; ATotalBytes, AFileCount, ADirCount: Int64; AIsFinished: Boolean);
    procedure HandleThumbnailReady(const AFilePath: string; ABitmap: TFtBitmap);
    function  HandleRuntimeTick(ANowMs: UInt64; out ANextDelayMs: Int32): Boolean;

    // Helper functions
    procedure SyncControlsFromMode(AMode: UInt32);
    function  ModeFromControls(): UInt32;
    procedure PopulateOpenWithTable();
    procedure ApplyChanges();
    function  GetIconName(const AFileName: string; AIsDir: Boolean): string;
    function  GetOwnerName(AUid: UInt32): string;
    function  GetGroupName(AGid: UInt32): string;
    function  FormatModeString(AMode: UInt32): string;
  public
    constructor Create(const APath: string; AParentWindow: TFtWindow = nil); reintroduce;
    constructor CreateForItem(AItem: TFileItem; AParentWindow: TFtWindow = nil);
    constructor CreateForItems(const AItems: array of TFileItem; AParentWindow: TFtWindow = nil);
    constructor CreateForPaths(const APaths: array of string; AParentWindow: TFtWindow = nil);
    procedure AfterConstruction(); override;
    destructor Destroy(); override;

    procedure CenterOnWindow(AParentWindow: TFtWindow = nil);

    static procedure Execute(AItem: TFileItem; AParentWindow: TFtWindow = nil); overload;
    static procedure Execute(const APath: string; AParentWindow: TFtWindow = nil); overload;
    static procedure Execute(const AItems: array of TFileItem; AParentWindow: TFtWindow = nil); overload;
    static procedure Execute(const APaths: array of string; AParentWindow: TFtWindow = nil); overload;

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
    property StagedMode: UInt32 read FStagedMode write FStagedMode;
  end;

function OctalFromMode(AMode: UInt32): string;
function ModeFromOctal(const AOctalStr: string; ADefault: UInt32): UInt32;
function FormatFileSize(Bytes: Int64): string;
function FormatThousands(AValue: Int64): string;

implementation

const
  POSIX_IRUSR = $0100;
  POSIX_IWUSR = $0080;
  POSIX_IXUSR = $0040;
  POSIX_IRGRP = $0020;
  POSIX_IWGRP = $0010;
  POSIX_IXGRP = $0008;
  POSIX_IROTH = $0004;
  POSIX_IWOTH = $0002;
  POSIX_IXOTH = $0001;
  POSIX_IFMT  = $F000;
  POSIX_IFDIR = $4000;

type
  TLinuxStatBuf = array[0..143] of Byte;
  PUInt32 = ^UInt32;
  PInt64  = ^Int64;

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

function getpwuid(uid: cuint): PPasswd; external 'c' name 'getpwuid';
function getgrgid(gid: cuint): PGroup; external 'c' name 'getgrgid';
function c_lstat(path: PChar; buf: Pointer): cint; external 'c' name 'lstat';
function c_chmod(path: PChar; mode: cuint32): cint; external 'c' name 'chmod';
function c_rename(oldpath, newpath: PChar): cint; external 'c' name 'rename';

function StatMode(const ABuf: TLinuxStatBuf): UInt32;
begin
  Result := PUInt32(@ABuf[24])^;
end;

function StatUid(const ABuf: TLinuxStatBuf): UInt32;
begin
  Result := PUInt32(@ABuf[28])^;
end;

function StatGid(const ABuf: TLinuxStatBuf): UInt32;
begin
  Result := PUInt32(@ABuf[32])^;
end;

function StatSize(const ABuf: TLinuxStatBuf): Int64;
begin
  Result := PInt64(@ABuf[48])^;
end;

function StatATime(const ABuf: TLinuxStatBuf): Int64;
begin
  Result := PInt64(@ABuf[72])^;
end;

function StatMTime(const ABuf: TLinuxStatBuf): Int64;
begin
  Result := PInt64(@ABuf[88])^;
end;

function FormatUnixDateTime(ASec: Int64): string;
var
  dt: DateUtils.TDateTime;
begin
  dt := MakeInstantUnix(ASec).ToLocalDateTime(SystemOffset());
  Result := Format('%.4d-%.2d-%.2d %.2d:%.2d:%.2d', [
    dt.Date.Year, dt.Date.Month, dt.Date.Day,
    dt.Time.Hour, dt.Time.Minute, dt.Time.Second
  ]);
end;

function FormatThousands(AValue: Int64): string;
var
  s, sign: string;
  i, cnt: Int32;
begin
  if AValue < 0 then
  begin
    sign := '-';
    s := IntToStr(-AValue);
  end
  else
  begin
    sign := '';
    s := IntToStr(AValue);
  end;
  Result := '';
  cnt := 0;
  for i := Length(s) - 1 downto 0 do
  begin
    if (cnt > 0) and ((cnt mod 3) = 0) then
      Result := ',' + Result;
    Result := Chr(s[i]) + Result;
    Inc(cnt);
  end;
  Result := sign + Result;
end;

function OctalFromMode(AMode: UInt32): string;
var
  oct: Int32;
begin
  oct := Int32(AMode and 511);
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

function ModeFromOctal(const AOctalStr: string; ADefault: UInt32): UInt32;
var
  s: string;
  val, i: Int32;
  b: Byte;
begin
  s := Trim(AOctalStr);
  if s = '' then Exit(ADefault);
  if (Length(s) > 0) and (s[0] = Ord('0')) then
    Delete(s, 0, 1);
  if (Length(s) < 3) or (Length(s) > 4) then Exit(ADefault);

  val := 0;
  for i := 0 to Length(s) - 1 do
  begin
    b := Byte(s[i]);
    if (b < Ord('0')) or (b > Ord('7')) then Exit(ADefault);
    val := (val shl 3) or (b - Ord('0'));
  end;
  Result := UInt32(val);
end;

{ TFilePropertiesDialog }

constructor TFilePropertiesDialog.Create(const APath: string; AParentWindow: TFtWindow = nil);
begin
  ApplyFileSamaStyles();
  inherited Create(480, 560, 'Properties', 'TFilePropertiesDialog');
  WindowType := ftwtDialog;
  FInitKind := fpkSinglePath;
  FInitPath := APath;
  FParentWin := AParentWindow;
end;

constructor TFilePropertiesDialog.CreateForItem(AItem: TFileItem; AParentWindow: TFtWindow = nil);
begin
  ApplyFileSamaStyles();
  inherited Create(480, 560, 'Properties', 'TFilePropertiesDialog');
  WindowType := ftwtDialog;
  FInitKind := fpkSingleItem;
  FInitItem := AItem;
  FParentWin := AParentWindow;
end;

constructor TFilePropertiesDialog.CreateForItems(const AItems: array of TFileItem; AParentWindow: TFtWindow = nil);
var
  i: Int32;
begin
  ApplyFileSamaStyles();
  inherited Create(480, 560, 'Properties', 'TFilePropertiesDialog');
  WindowType := ftwtDialog;
  FInitKind := fpkMultipleItems;
  SetLength(FInitItems, Length(AItems));
  for i := 0 to High(AItems) do
    FInitItems[i] := AItems[i];
  FParentWin := AParentWindow;
end;

constructor TFilePropertiesDialog.CreateForPaths(const APaths: array of string; AParentWindow: TFtWindow = nil);
var
  i: Int32;
begin
  ApplyFileSamaStyles();
  inherited Create(480, 560, 'Properties', 'TFilePropertiesDialog');
  WindowType := ftwtDialog;
  FInitKind := fpkMultiplePaths;
  SetLength(FInitPaths, Length(APaths));
  for i := 0 to High(APaths) do
    FInitPaths[i] := APaths[i];
  FParentWin := AParentWindow;
end;

procedure TFilePropertiesDialog.AfterConstruction();
var
  paths, names: array of string;
  i: Int32;
begin
  inherited AfterConstruction();
  ResolveControls();
  SetupBindings();

  case FInitKind of
    fpkSingleItem:
      PopulateSingleItem(FInitItem);
    fpkSinglePath:
      PopulateSinglePath(FInitPath);
    fpkMultipleItems:
      begin
        if Length(FInitItems) = 1 then
          PopulateSingleItem(FInitItems[0])
        else
        begin
          SetLength(paths, Length(FInitItems));
          SetLength(names, Length(FInitItems));
          for i := 0 to High(FInitItems) do
          begin
            paths[i] := FInitItems[i].FullPath;
            names[i] := FInitItems[i].Name;
          end;
          PopulateMultiple(paths, names);
        end;
      end;
    fpkMultiplePaths:
      begin
        if Length(FInitPaths) = 1 then
          PopulateSinglePath(FInitPaths[0])
        else
        begin
          SetLength(names, Length(FInitPaths));
          for i := 0 to High(FInitPaths) do
            names[i] := ExtractFileName(FInitPaths[i]);
          PopulateMultiple(FInitPaths, names);
        end;
      end;
  end;

  CenterOnWindow(FParentWin);
  TFtApp.RegisterRuntimeTick(@HandleRuntimeTick);
end;

destructor TFilePropertiesDialog.Destroy();
begin
  TFtApp.UnregisterRuntimeTick(@HandleRuntimeTick);
  GetSharedThumbnailService().UnregisterListener(@HandleThumbnailReady);
  if FSizeThread <> nil then
  begin
    FSizeThread.Terminate();
    FSizeThread.WaitFor();
    FSizeThread := nil;
  end;
  SetLength(FPaths, 0);
  SetLength(FOriginalNames, 0);
  SetLength(FAppsList, 0);
  SetLength(FInitItems, 0);
  SetLength(FInitPaths, 0);
  FInitItem := nil;
  FParentWin := nil;
  inherited Destroy();
end;

function TFilePropertiesDialog.HandleRuntimeTick(ANowMs: UInt64; out ANextDelayMs: Int32): Boolean;
begin
  if FSizeThread <> nil then
    FSizeThread.PollProgress();
  GetSharedThumbnailService().PollDeliveries();
  ANextDelayMs := 50;
  Result := True;
end;

procedure TFilePropertiesDialog.CenterOnWindow(AParentWindow: TFtWindow = nil);
var
  dlgW, dlgH: Int32;
  parentX, parentY, parentW, parentH: Int32;
  screenW, screenH, posX, posY: Int32;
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

static procedure TFilePropertiesDialog.Execute(AItem: TFileItem; AParentWindow: TFtWindow = nil);
var
  dlg: TFilePropertiesDialog;
begin
  dlg := TFilePropertiesDialog.CreateForItem(AItem, AParentWindow);
  try
    dlg.ShowModal();
  finally
    dlg.Free();
  end;
end;

static procedure TFilePropertiesDialog.Execute(const APath: string; AParentWindow: TFtWindow = nil);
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

static procedure TFilePropertiesDialog.Execute(const AItems: array of TFileItem; AParentWindow: TFtWindow = nil);
var
  dlg: TFilePropertiesDialog;
begin
  dlg := TFilePropertiesDialog.CreateForItems(AItems, AParentWindow);
  try
    dlg.ShowModal();
  finally
    dlg.Free();
  end;
end;

static procedure TFilePropertiesDialog.Execute(const APaths: array of string; AParentWindow: TFtWindow = nil);
var
  dlg: TFilePropertiesDialog;
begin
  dlg := TFilePropertiesDialog.CreateForPaths(APaths, AParentWindow);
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

function TFilePropertiesDialog.GetOwnerName(AUid: UInt32): string;
var
  pw: PPasswd;
begin
  pw := getpwuid(AUid);
  if (pw <> nil) and (pw^.pw_name <> nil) then
    Result := Format('%s (%d)', [string(pw^.pw_name), AUid])
  else
    Result := IntToStr(Int64(AUid));
end;

function TFilePropertiesDialog.GetGroupName(AGid: UInt32): string;
var
  gr: PGroup;
begin
  gr := getgrgid(AGid);
  if (gr <> nil) and (gr^.gr_name <> nil) then
    Result := Format('%s (%d)', [string(gr^.gr_name), AGid])
  else
    Result := IntToStr(Int64(AGid));
end;

function TFilePropertiesDialog.FormatModeString(AMode: UInt32): string;
  function PermChar(AMask: UInt32; const ACh: string): string;
  begin
    if (AMode and AMask) <> 0 then
      Result := ACh
    else
      Result := '-';
  end;
begin
  Result :=
    PermChar(POSIX_IRUSR, 'r') + PermChar(POSIX_IWUSR, 'w') + PermChar(POSIX_IXUSR, 'x') +
    PermChar(POSIX_IRGRP, 'r') + PermChar(POSIX_IWGRP, 'w') + PermChar(POSIX_IXGRP, 'x') +
    PermChar(POSIX_IROTH, 'r') + PermChar(POSIX_IWOTH, 'w') + PermChar(POSIX_IXOTH, 'x');
end;

procedure TFilePropertiesDialog.SyncControlsFromMode(AMode: UInt32);
var
  uR, uW, gR, gW, othR, othW, hasExec: Boolean;
begin
  FUpdatingControls := True;
  try
    FStagedMode := AMode;

    uR := (AMode and POSIX_IRUSR) <> 0;
    uW := (AMode and POSIX_IWUSR) <> 0;
    gR := (AMode and POSIX_IRGRP) <> 0;
    gW := (AMode and POSIX_IWGRP) <> 0;
    othR := (AMode and POSIX_IROTH) <> 0;
    othW := (AMode and POSIX_IWOTH) <> 0;
    hasExec := ((AMode and (POSIX_IXUSR or POSIX_IXGRP or POSIX_IXOTH)) <> 0);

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

function TFilePropertiesDialog.ModeFromControls(): UInt32;
var
  m: UInt32;
begin
  m := 0;

  if FCmbOwnerAccess <> nil then
    case FCmbOwnerAccess.SelectedIndex of
      0: m := m or POSIX_IRUSR or POSIX_IWUSR;
      1: m := m or POSIX_IRUSR;
    end;

  if FCmbGroupAccess <> nil then
    case FCmbGroupAccess.SelectedIndex of
      0: m := m or POSIX_IRGRP or POSIX_IWGRP;
      1: m := m or POSIX_IRGRP;
    end;

  if FCmbOthersAccess <> nil then
    case FCmbOthersAccess.SelectedIndex of
      0: m := m or POSIX_IROTH or POSIX_IWOTH;
      1: m := m or POSIX_IROTH;
    end;

  if (FChkExecutable <> nil) and FChkExecutable.Checked then
  begin
    m := m or POSIX_IXUSR;
    if (m and POSIX_IRGRP) <> 0 then m := m or POSIX_IXGRP;
    if (m and POSIX_IROTH) <> 0 then m := m or POSIX_IXOTH;
  end;

  Result := m;
end;

procedure TFilePropertiesDialog.HandleAccessComboChange(Sender: TObject; SelectedIndex: Int32; const Text: string);
var
  m: UInt32;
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
  m: UInt32;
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
  newMode: UInt32;
begin
  if FUpdatingControls then Exit;
  newMode := ModeFromOctal(Text, FStagedMode);
  if newMode <> FStagedMode then
    SyncControlsFromMode(newMode);
end;

procedure TFilePropertiesDialog.PopulateOpenWithTable();
var
  i, rowIdx: Int32;
  emptyCells: array of string;
begin
  if FTblApps = nil then Exit;
  FTblApps.Clear();

  if FIsDirectory or (FMimeType = '') then
  begin
    if FNotebook <> nil then
    begin
      if Assigned(FTabOpenWith) then
        FTabOpenWith.Visible := False;
    end;
    Exit;
  end;

  FAppsList := FindAppsForMime(FMimeType);
  SetLength(emptyCells, 0);

  for i := 0 to High(FAppsList) do
  begin
    rowIdx := FTblApps.AddRow(emptyCells);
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
  selRow: Int32;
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
  i: Int32;

  procedure ApplyRecursive(const ADir: string; AFileM, ADirM: UInt32);
  var
    entries: TList<TDirEntry>;
    entry: TDirEntry;
    idx: Int32;
    childPath: string;
  begin
    try
      entries := ListDirectory(ADir);
    except
      entries := nil;
    end;
    if entries = nil then Exit;

    try
      for idx := 0 to entries.Count - 1 do
      begin
        entry := entries[idx];
        childPath := IncludeTrailingPathDelimiter(ADir) + entry.Name;

        if entry.Kind = fkDirectory then
        begin
          c_chmod(PChar(childPath), ADirM);
          ApplyRecursive(childPath, AFileM, ADirM);
        end
        else
          c_chmod(PChar(childPath), AFileM);
      end;
    finally
      entries.Free();
    end;
  end;

var
  dirMode, fileMode: UInt32;
begin
  fileMode := FStagedMode;
  dirMode := FStagedMode or POSIX_IXUSR or POSIX_IXGRP or POSIX_IXOTH;

  for i := 0 to High(FPaths) do
  begin
    if DirectoryExists(FPaths[i]) then
    begin
      c_chmod(PChar(FPaths[i]), dirMode);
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
        [szStr, FormatThousands(ATotalBytes), AFileCount + ADirCount, ADirCount, AFileCount])
    else
      FLblSize.Text := Format('%s (%s bytes), %d file(s)',
        [szStr, FormatThousands(ATotalBytes), AFileCount]);
  end
  else
  begin
    FLblSize.Text := Format('Calculating... %s (%d items)', [szStr, AFileCount + ADirCount]);
  end;
end;

procedure TFilePropertiesDialog.ApplyChanges();
var
  i: Int32;
  oldPath, newPath, dirPart, newName: string;
begin
  if not FIsMultiSelect and (Length(FPaths) = 1) and (FTxtName <> nil) then
  begin
    newName := Trim(FTxtName.Text);
    if (newName <> '') and (newName <> FOriginalNames[0]) then
    begin
      oldPath := FPaths[0];
      dirPart := ExtractFilePath(oldPath);
      newPath := IncludeTrailingPathDelimiter(dirPart) + newName;
      if c_rename(PChar(oldPath), PChar(newPath)) = 0 then
      begin
        FPaths[0] := newPath;
        FOriginalNames[0] := newName;
        Title := newName + ' Properties';
        if FLblPath <> nil then
          FLblPath.Text := newPath;
      end;
    end;
  end;

  for i := 0 to High(FPaths) do
  begin
    if FileExists(FPaths[i]) or DirectoryExists(FPaths[i]) then
      c_chmod(PChar(FPaths[i]), FStagedMode);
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

procedure TFilePropertiesDialog.HandleKey(Sender: TObject; AKey: UInt32; AIsDown: Boolean);
begin
  if not AIsDown then Exit;
  if AKey = $FF1B then
    HandleCancelClick(nil)
  else if (AKey = $FF0D) or (AKey = $FF8D) then
    HandleOkClick(nil);
end;

procedure TFilePropertiesDialog.PopulateSingleItem(AItem: TFileItem);
var
  st: TLinuxStatBuf;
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

  FillByte(st[0], SizeOf(st), 0);
  hasStat := (c_lstat(PChar(AItem.FullPath), @st[0]) = 0);
  if hasStat then
  begin
    FInitialMode := StatMode(st) and 511;
    FStagedMode := FInitialMode;
  end
  else
  begin
    FInitialMode := 420;
    FStagedMode := FInitialMode;
  end;

  if FLblFreeSpace <> nil then
    FLblFreeSpace.Text := GetAvailableDiskSpace(AItem.FullPath);

  if FLblModified <> nil then
    FLblModified.Text := AItem.ModTimeFormatted;

  if FLblAccessed <> nil then
  begin
    if hasStat then
      FLblAccessed.Text := FormatUnixDateTime(StatATime(st))
    else
      FLblAccessed.Text := '--';
  end;

  if FLblOwner <> nil then
  begin
    if hasStat then
      FLblOwner.Text := GetOwnerName(StatUid(st))
    else
      FLblOwner.Text := '--';
  end;

  if FLblGroup <> nil then
  begin
    if hasStat then
      FLblGroup.Text := GetGroupName(StatGid(st))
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
      FLblSize.Text := Format('%s (%s bytes)', [AItem.SizeFormatted, FormatThousands(AItem.Size)]);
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
        FImgIcon.LoadSVGFromString(FtApp().GetIconSvg(iconName, FtApp().DarkMode));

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
  st: TLinuxStatBuf;
  itemName, iconName, typeDesc, mimeStr: string;
  hasStat, isDir: Boolean;
  thumbBmp: TFtBitmap;
  modeVal: UInt32;
  szVal, mtimeVal: Int64;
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

  FillByte(st[0], SizeOf(st), 0);
  hasStat := (c_lstat(PChar(APath), @st[0]) = 0);
  if hasStat then
  begin
    modeVal := StatMode(st);
    isDir := ((modeVal and POSIX_IFMT) = POSIX_IFDIR);
    FInitialMode := modeVal and 511;
    szVal := StatSize(st);
    mtimeVal := StatMTime(st);
  end
  else
  begin
    isDir := DirectoryExists(APath);
    FInitialMode := 420;
    szVal := 0;
    mtimeVal := 0;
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
      FLblModified.Text := FormatUnixDateTime(mtimeVal)
    else
      FLblModified.Text := '--';
  end;

  if FLblAccessed <> nil then
  begin
    if hasStat then
      FLblAccessed.Text := FormatUnixDateTime(StatATime(st))
    else
      FLblAccessed.Text := '--';
  end;

  if FLblOwner <> nil then
  begin
    if hasStat then
      FLblOwner.Text := GetOwnerName(StatUid(st))
    else
      FLblOwner.Text := '--';
  end;

  if FLblGroup <> nil then
  begin
    if hasStat then
      FLblGroup.Text := GetGroupName(StatGid(st))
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
        FLblSize.Text := Format('%s (%s bytes)', [FormatFileSize(szVal), FormatThousands(szVal)])
      else
        FLblSize.Text := '--';
    end;
  end;

  if FImgIcon <> nil then
  begin
    thumbBmp := nil;
    if not isDir and hasStat then
      thumbBmp := GetSharedThumbnailService().GetCachedBitmap(APath, 48, mtimeVal);

    if thumbBmp <> nil then
      FImgIcon.SetBitmap(thumbBmp, False)
    else
    begin
      if FtApp().HasIcon(iconName) then
        FImgIcon.LoadSVGFromString(FtApp().GetIconSvg(iconName, FtApp().DarkMode));

      if not isDir and hasStat and TThumbnailGenerator.CanGenerate(APath) then
      begin
        GetSharedThumbnailService().RegisterListener(@HandleThumbnailReady);
        GetSharedThumbnailService().Enqueue(APath, mtimeVal, 48, FtApp().DarkMode);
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
  i: Int32;
  st: TLinuxStatBuf;
  sharedDir: string;
  hasDirs: Boolean;
  firstMode, curMode: UInt32;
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

  for i := 0 to High(APaths) do
  begin
    FillByte(st[0], SizeOf(st), 0);
    if c_lstat(PChar(APaths[i]), @st[0]) = 0 then
    begin
      curMode := StatMode(st);
      if i = 0 then
        firstMode := curMode and 511
      else if (curMode and 511) <> firstMode then
        modesIdentical := False;

      if (curMode and POSIX_IFMT) = POSIX_IFDIR then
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
    FStagedMode := 420;

  SyncControlsFromMode(FStagedMode);

  if FLblOwner <> nil then
    FLblOwner.Text := 'Multiple owners';

  if FLblGroup <> nil then
    FLblGroup.Text := 'Multiple groups';

  if FBtnApplyEnclosed <> nil then
    FBtnApplyEnclosed.Visible := hasDirs;

  if FLblSize <> nil then
    FLblSize.Text := 'Calculating total size...';

  FSizeThread := TDirectorySizeThread.CreateMulti(APaths, @HandleSizeProgress);

  if FImgIcon <> nil then
  begin
    if FtApp().HasIcon('folder-open') then
      FImgIcon.LoadSVGFromString(FtApp().GetIconSvg('folder-open', FtApp().DarkMode))
    else if FtApp().HasIcon('file') then
      FImgIcon.LoadSVGFromString(FtApp().GetIconSvg('file', FtApp().DarkMode));
  end;

  PopulateOpenWithTable();
end;

end.
