// filesama.operations.pas — consolidated file operations progress dialog and host manager
// Copyright (c) 2026 Dio Affriza — SPDX-License-Identifier: MPL-2.0

unit FileSama.Operations;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, StrUtils, BaseUnix, ctypes,
  ftpas, ftpas.types, ftpas.api, ftpas.app, ftpas.widget, ftpas.controls,
  ftpas.layouts, ftpas.views, ftpas.window, ftpas.ftml, ftpas.canvas, ftpas.creative,
  FileSama.Ops.Ipc, FileSama.Ops.Engine, FileSama.Styles;

type
  TFileOperationsDialog = class;

  { TFileOpsNotificationHelper — FreeDesktop desktop notification dispatcher }
  TFileOpsNotificationHelper = class
  public
    class procedure SendNotification(const ATitle, ABody: string; const AIcon: string = 'system-file-manager');
  end;

  { TFileOperationsDialog — declarative FTML dialog showing consolidated progress }
  TFileOperationsDialog = class(TFtFTMLForm)
  private
    FImgHeaderIcon         : TFtImage;
    FLblHeaderTitle        : TFtLabel;

    FCardPrimary           : TFtContainer;
    FLblPrimaryTitle       : TFtLabel;
    FLblPrimaryPercent     : TFtLabel;
    FLblPrimaryCurrentFile : TFtLabel;
    FPbPrimary             : TFtProgressBar;
    FLblPrimaryStats       : TFtLabel;
    FBtnPrimaryPause       : TFtButton;
    FBtnPrimaryCancel      : TFtButton;

    FCardSecondary         : TFtContainer;
    FLblSecondaryTitle     : TFtLabel;
    FLblSecondaryPercent   : TFtLabel;
    FLblSecondaryCurrentFile: TFtLabel;
    FPbSecondary           : TFtProgressBar;
    FLblSecondaryStats     : TFtLabel;
    FBtnSecondaryPause     : TFtButton;
    FBtnSecondaryCancel    : TFtButton;

    FCardConflict          : TFtContainer;
    FLblConflictTitle      : TFtLabel;
    FLblConflictDetail     : TFtLabel;
    FBtnConflictReplace    : TFtButton;
    FBtnConflictSkip       : TFtButton;
    FBtnConflictRename     : TFtButton;
    FChkConflictApplyAll   : TFtCheckBox;

    FCardDetails           : TFtContainer;
    FAreaSpeedGraph        : TFtDrawingArea;
    FLblMetricRemainingBytes: TFtLabel;
    FLblMetricRemainingItems: TFtLabel;
    FLblMetricSpeedAverage : TFtLabel;
    FLblMetricElapsedTime  : TFtLabel;
    FBtnDetailsToggle      : TFtButton;
    FDetailsExpanded       : Boolean;

    FLblOverallSummary     : TFtLabel;
    FBtnCloseAll           : TFtButton;

    FPrimaryTask           : TFileOperationTask;
    FSecondaryTask         : TFileOperationTask;
    FConflictTask          : TFileOperationTask;

    procedure ResolveControls();
    procedure HandlePrimaryPause(Sender: TObject);
    procedure HandlePrimaryCancel(Sender: TObject);
    procedure HandleSecondaryPause(Sender: TObject);
    procedure HandleSecondaryCancel(Sender: TObject);
    procedure HandleConflictReplace(Sender: TObject);
    procedure HandleConflictSkip(Sender: TObject);
    procedure HandleConflictRename(Sender: TObject);
    procedure HandleCloseClick(Sender: TObject);
    procedure HandleGraphPaint(Sender: TObject; Canvas: TFtCanvas);
    procedure AdjustWindowDimensions();
  public
    constructor Create(AParentWindow: TFtWindow = nil); reintroduce;
    destructor Destroy(); override;

    procedure CenterOnScreen();
    procedure UpdateFromTasks(ATasks: TFPList);
    procedure HandleToggleDetails(Sender: TObject);

    property CardPrimary: TFtContainer read FCardPrimary;
    property CardSecondary: TFtContainer read FCardSecondary;
    property CardConflict: TFtContainer read FCardConflict;
    property CardDetails: TFtContainer read FCardDetails;
    property DetailsExpanded: Boolean read FDetailsExpanded;
    property PrimaryTask: TFileOperationTask read FPrimaryTask;
    property SecondaryTask: TFileOperationTask read FSecondaryTask;
  end;

  { TFileOperationsManager — coordinates IPC server, worker thread pool, and UI }
  TFileOperationsManager = class
  private
    FServer         : TFileOpsIpcServer;
    FDialog         : TFileOperationsDialog;
    FTasks          : TFPList; // list of TFileOperationTask
    FCompletedCount : Integer;
    FIdleTicks      : Integer;
    FRunning        : Boolean;

    procedure HandleIpcMessage(Sender: TObject; AClientFd: cint; AMsg: TFileOpsIpcMessage);
    procedure StartPendingTasks();
    procedure CleanupFinishedTasks();
    procedure BroadcastTaskProgress();
    procedure HandleTaskComplete(ATask: TFileOperationTask);
  public
    constructor Create(const ACustomSocketName: string = '');
    destructor Destroy(); override;

    function  Enqueue(const AOpType: string; const ASources: array of string;
                      const ADestination: string; const ACollision: string = 'prompt'): string;
    procedure ControlTask(const AId, AAction: string);
    procedure ResolveTask(const AId, AResolution: string; AApplyAll: Boolean);

    procedure Tick();
    procedure Run();
    procedure Stop();

    property Server: TFileOpsIpcServer read FServer;
    property Dialog: TFileOperationsDialog read FDialog;
    property Tasks: TFPList read FTasks;
    property Running: Boolean read FRunning;
  end;

function GetSharedOperationsManager(): TFileOperationsManager;

implementation

function libc_system(cmd: PChar): cint; cdecl; external 'c' name 'system';

var
  GSharedManager: TFileOperationsManager = nil;

function GetSharedOperationsManager(): TFileOperationsManager;
begin
  if GSharedManager = nil then
    GSharedManager := TFileOperationsManager.Create();
  Result := GSharedManager;
end;

procedure OperationsTimerCallback(UserData: Pointer); cdecl;
begin
  if UserData <> nil then
    TFileOperationsManager(UserData).Tick();
end;

{ TFileOpsNotificationHelper }

class procedure TFileOpsNotificationHelper.SendNotification(const ATitle, ABody: string;
  const AIcon: string = 'system-file-manager');
var
  tEsc, bEsc, cmd: string;
begin
  tEsc := StringReplace(ATitle, '"', '\"', [rfReplaceAll]);
  bEsc := StringReplace(ABody, '"', '\"', [rfReplaceAll]);
  cmd := Format('notify-send -a "Filesama" -i "%s" "%s" "%s" >/dev/null 2>&1 &',
                [AIcon, tEsc, bEsc]);
  libc_system(PChar(cmd));
end;

{ TFileOperationsDialog }

constructor TFileOperationsDialog.Create(AParentWindow: TFtWindow = nil);
begin
  ApplyFileSamaStyles();
  inherited Create(520, 380, 'File Operations', 'TFileOperationsDialog');
  WindowType := ftwtDialog;
  FPrimaryTask := nil;
  FSecondaryTask := nil;
  FConflictTask := nil;
  FCardDetails := nil;
  FAreaSpeedGraph := nil;
  FLblMetricRemainingBytes := nil;
  FLblMetricRemainingItems := nil;
  FLblMetricSpeedAverage := nil;
  FLblMetricElapsedTime := nil;
  FBtnDetailsToggle := nil;
  FDetailsExpanded := False;

  ResolveControls();
  CenterOnScreen();
end;

destructor TFileOperationsDialog.Destroy();
begin
  inherited Destroy();
end;

procedure TFileOperationsDialog.CenterOnScreen();
var
  screenW, screenH, posX, posY: Integer;
begin
  screenW := FtApp().ScreenWidth;
  screenH := FtApp().ScreenHeight;
  if screenW <= 0 then screenW := 1920;
  if screenH <= 0 then screenH := 1080;

  posX := (screenW - Width) div 2;
  posY := (screenH - Height) div 2;
  if posX < 20 then posX := 20;
  if posY < 40 then posY := 40;

  SetPosition(posX, posY);
end;

procedure TFileOperationsDialog.ResolveControls();
var
  w: TFtWidget;
begin
  w := FindWidget('imgHeaderIcon');
  if w is TFtImage then FImgHeaderIcon := TFtImage(w) else FImgHeaderIcon := nil;

  w := FindWidget('lblHeaderTitle');
  if w is TFtLabel then FLblHeaderTitle := TFtLabel(w) else FLblHeaderTitle := nil;

  w := FindWidget('taskCardPrimary');
  if w is TFtContainer then FCardPrimary := TFtContainer(w) else FCardPrimary := nil;

  w := FindWidget('lblPrimaryTitle');
  if w is TFtLabel then FLblPrimaryTitle := TFtLabel(w) else FLblPrimaryTitle := nil;

  w := FindWidget('lblPrimaryPercent');
  if w is TFtLabel then FLblPrimaryPercent := TFtLabel(w) else FLblPrimaryPercent := nil;

  w := FindWidget('lblPrimaryCurrentFile');
  if w is TFtLabel then FLblPrimaryCurrentFile := TFtLabel(w) else FLblPrimaryCurrentFile := nil;

  w := FindWidget('pbPrimary');
  if w is TFtProgressBar then
  begin
    FPbPrimary := TFtProgressBar(w);
    FPbPrimary.SetRange(0.0, 100.0);
  end
  else
    FPbPrimary := nil;

  w := FindWidget('lblPrimaryStats');
  if w is TFtLabel then FLblPrimaryStats := TFtLabel(w) else FLblPrimaryStats := nil;

  w := FindWidget('btnPrimaryPause');
  if w is TFtButton then
  begin
    FBtnPrimaryPause := TFtButton(w);
    FBtnPrimaryPause.OnClick := @HandlePrimaryPause;
  end
  else
    FBtnPrimaryPause := nil;

  w := FindWidget('btnPrimaryCancel');
  if w is TFtButton then
  begin
    FBtnPrimaryCancel := TFtButton(w);
    FBtnPrimaryCancel.OnClick := @HandlePrimaryCancel;
  end
  else
    FBtnPrimaryCancel := nil;

  w := FindWidget('taskCardSecondary');
  if w is TFtContainer then FCardSecondary := TFtContainer(w) else FCardSecondary := nil;

  w := FindWidget('lblSecondaryTitle');
  if w is TFtLabel then FLblSecondaryTitle := TFtLabel(w) else FLblSecondaryTitle := nil;

  w := FindWidget('lblSecondaryPercent');
  if w is TFtLabel then FLblSecondaryPercent := TFtLabel(w) else FLblSecondaryPercent := nil;

  w := FindWidget('lblSecondaryCurrentFile');
  if w is TFtLabel then FLblSecondaryCurrentFile := TFtLabel(w) else FLblSecondaryCurrentFile := nil;

  w := FindWidget('pbSecondary');
  if w is TFtProgressBar then
  begin
    FPbSecondary := TFtProgressBar(w);
    FPbSecondary.SetRange(0.0, 100.0);
  end
  else
    FPbSecondary := nil;

  w := FindWidget('lblSecondaryStats');
  if w is TFtLabel then FLblSecondaryStats := TFtLabel(w) else FLblSecondaryStats := nil;

  w := FindWidget('btnSecondaryPause');
  if w is TFtButton then
  begin
    FBtnSecondaryPause := TFtButton(w);
    FBtnSecondaryPause.OnClick := @HandleSecondaryPause;
  end
  else
    FBtnSecondaryPause := nil;

  w := FindWidget('btnSecondaryCancel');
  if w is TFtButton then
  begin
    FBtnSecondaryCancel := TFtButton(w);
    FBtnSecondaryCancel.OnClick := @HandleSecondaryCancel;
  end
  else
    FBtnSecondaryCancel := nil;

  w := FindWidget('conflictCard');
  if w is TFtContainer then FCardConflict := TFtContainer(w) else FCardConflict := nil;

  w := FindWidget('lblConflictTitle');
  if w is TFtLabel then FLblConflictTitle := TFtLabel(w) else FLblConflictTitle := nil;

  w := FindWidget('lblConflictDetail');
  if w is TFtLabel then FLblConflictDetail := TFtLabel(w) else FLblConflictDetail := nil;

  w := FindWidget('btnConflictReplace');
  if w is TFtButton then
  begin
    FBtnConflictReplace := TFtButton(w);
    FBtnConflictReplace.OnClick := @HandleConflictReplace;
  end
  else
    FBtnConflictReplace := nil;

  w := FindWidget('btnConflictSkip');
  if w is TFtButton then
  begin
    FBtnConflictSkip := TFtButton(w);
    FBtnConflictSkip.OnClick := @HandleConflictSkip;
  end
  else
    FBtnConflictSkip := nil;

  w := FindWidget('btnConflictRename');
  if w is TFtButton then
  begin
    FBtnConflictRename := TFtButton(w);
    FBtnConflictRename.OnClick := @HandleConflictRename;
  end
  else
    FBtnConflictRename := nil;

  w := FindWidget('chkConflictApplyAll');
  if w is TFtCheckBox then FChkConflictApplyAll := TFtCheckBox(w) else FChkConflictApplyAll := nil;

  w := FindWidget('detailsPanel');
  if w is TFtContainer then FCardDetails := TFtContainer(w) else FCardDetails := nil;

  w := FindWidget('areaSpeedGraph');
  if w is TFtDrawingArea then
  begin
    FAreaSpeedGraph := TFtDrawingArea(w);
    FAreaSpeedGraph.OnPaint := @HandleGraphPaint;
  end
  else
    FAreaSpeedGraph := nil;

  w := FindWidget('lblMetricRemainingBytes');
  if w is TFtLabel then FLblMetricRemainingBytes := TFtLabel(w) else FLblMetricRemainingBytes := nil;

  w := FindWidget('lblMetricRemainingItems');
  if w is TFtLabel then FLblMetricRemainingItems := TFtLabel(w) else FLblMetricRemainingItems := nil;

  w := FindWidget('lblMetricSpeedAverage');
  if w is TFtLabel then FLblMetricSpeedAverage := TFtLabel(w) else FLblMetricSpeedAverage := nil;

  w := FindWidget('lblMetricElapsedTime');
  if w is TFtLabel then FLblMetricElapsedTime := TFtLabel(w) else FLblMetricElapsedTime := nil;

  w := FindWidget('btnDetailsToggle');
  if w is TFtButton then
  begin
    FBtnDetailsToggle := TFtButton(w);
    FBtnDetailsToggle.OnClick := @HandleToggleDetails;
  end
  else
    FBtnDetailsToggle := nil;

  w := FindWidget('lblOverallSummary');
  if w is TFtLabel then FLblOverallSummary := TFtLabel(w) else FLblOverallSummary := nil;

  w := FindWidget('btnCloseAll');
  if w is TFtButton then
  begin
    FBtnCloseAll := TFtButton(w);
    FBtnCloseAll.OnClick := @HandleCloseClick;
  end
  else
    FBtnCloseAll := nil;
end;

procedure TFileOperationsDialog.HandlePrimaryPause(Sender: TObject);
begin
  if (FPrimaryTask <> nil) and (FPrimaryTask.WorkerThread <> nil) then
  begin
    if FPrimaryTask.Status = fosPaused then
    begin
      FPrimaryTask.WorkerThread.Resume();
      if FBtnPrimaryPause <> nil then FBtnPrimaryPause.Text := 'Pause';
    end
    else if FPrimaryTask.Status = fosRunning then
    begin
      FPrimaryTask.WorkerThread.Pause();
      if FBtnPrimaryPause <> nil then FBtnPrimaryPause.Text := 'Resume';
    end;
  end;
end;

procedure TFileOperationsDialog.HandlePrimaryCancel(Sender: TObject);
begin
  if (FPrimaryTask <> nil) and (FPrimaryTask.WorkerThread <> nil) then
    FPrimaryTask.WorkerThread.Cancel();
end;

procedure TFileOperationsDialog.HandleSecondaryPause(Sender: TObject);
begin
  if (FSecondaryTask <> nil) and (FSecondaryTask.WorkerThread <> nil) then
  begin
    if FSecondaryTask.Status = fosPaused then
    begin
      FSecondaryTask.WorkerThread.Resume();
      if FBtnSecondaryPause <> nil then FBtnSecondaryPause.Text := 'Pause';
    end
    else if FSecondaryTask.Status = fosRunning then
    begin
      FSecondaryTask.WorkerThread.Pause();
      if FBtnSecondaryPause <> nil then FBtnSecondaryPause.Text := 'Resume';
    end;
  end;
end;

procedure TFileOperationsDialog.HandleSecondaryCancel(Sender: TObject);
begin
  if (FSecondaryTask <> nil) and (FSecondaryTask.WorkerThread <> nil) then
    FSecondaryTask.WorkerThread.Cancel();
end;

procedure TFileOperationsDialog.HandleConflictReplace(Sender: TObject);
var
  applyAll: Boolean;
begin
  if FConflictTask <> nil then
  begin
    applyAll := (FChkConflictApplyAll <> nil) and FChkConflictApplyAll.Checked;
    if FConflictTask.WorkerThread <> nil then
      FConflictTask.WorkerThread.ResolveConflict(fcrReplace, applyAll);
    if FCardConflict <> nil then FCardConflict.Visible := False;
    FConflictTask := nil;
  end;
end;

procedure TFileOperationsDialog.HandleConflictSkip(Sender: TObject);
var
  applyAll: Boolean;
begin
  if FConflictTask <> nil then
  begin
    applyAll := (FChkConflictApplyAll <> nil) and FChkConflictApplyAll.Checked;
    if FConflictTask.WorkerThread <> nil then
      FConflictTask.WorkerThread.ResolveConflict(fcrSkip, applyAll);
    if FCardConflict <> nil then FCardConflict.Visible := False;
    FConflictTask := nil;
  end;
end;

procedure TFileOperationsDialog.HandleConflictRename(Sender: TObject);
var
  applyAll: Boolean;
begin
  if FConflictTask <> nil then
  begin
    applyAll := (FChkConflictApplyAll <> nil) and FChkConflictApplyAll.Checked;
    if FConflictTask.WorkerThread <> nil then
      FConflictTask.WorkerThread.ResolveConflict(fcrRename, applyAll);
    if FCardConflict <> nil then FCardConflict.Visible := False;
    FConflictTask := nil;
  end;
end;

procedure TFileOperationsDialog.HandleCloseClick(Sender: TObject);
begin
  Hide();
end;

procedure TFileOperationsDialog.HandleToggleDetails(Sender: TObject);
begin
  FDetailsExpanded := not FDetailsExpanded;
  if FDetailsExpanded then
  begin
    if FBtnDetailsToggle <> nil then FBtnDetailsToggle.Text := 'Fewer details ⌃';
    if FCardDetails <> nil then FCardDetails.Visible := True;
  end
  else
  begin
    if FBtnDetailsToggle <> nil then FBtnDetailsToggle.Text := 'More details ⌄';
    if FCardDetails <> nil then FCardDetails.Visible := False;
  end;
  AdjustWindowDimensions();
  if FDetailsExpanded and (FAreaSpeedGraph <> nil) then
    FAreaSpeedGraph.Invalidate();
end;

procedure TFileOperationsDialog.AdjustWindowDimensions();
var
  targetH: Integer;
begin
  targetH := 380;
  if FDetailsExpanded then
    Inc(targetH, 168);
  if ((FCardConflict <> nil) and FCardConflict.Visible) or
     ((FCardSecondary <> nil) and FCardSecondary.Visible) then
    Inc(targetH, 160);

  if Height <> targetH then
    SetSize(520, targetH);

  if (FCardSecondary <> nil) and (FCardPrimary <> nil) then
  begin
    if FDetailsExpanded and (FCardDetails <> nil) and FCardDetails.Visible then
      FCardSecondary.SetBounds(FCardSecondary.X, FCardDetails.Y + FCardDetails.Height + 12, FCardSecondary.Width, FCardSecondary.Height)
    else
      FCardSecondary.SetBounds(FCardSecondary.X, FCardPrimary.Y + FCardPrimary.Height + 12, FCardSecondary.Width, FCardSecondary.Height);
  end;
end;

procedure TFileOperationsDialog.HandleGraphPaint(Sender: TObject; Canvas: TFtCanvas);
var
  areaX, areaY, viewW, viewH: Integer;
  history: array[0..59] of Double;
  count, i: Integer;
  peakVal, maxScale: Double;
  lineY: Double;
  px1, py1, px2, py2: Double;
  colX, colW, colY, colH: Double;
  dx: Double;
  peakLabel: string;
  isDark: Boolean;
  bgR, bgG, bgB, bdR, bdG, bdB: Double;
  pkR, pkG, pkB, zeroR, zeroG, zeroB: Double;
  accR, accG, accB: Double;
begin
  if (Canvas = nil) or (Sender = nil) then Exit;

  isDark := FtApp().DarkMode;
  if isDark then
  begin
    bgR := 0.11; bgG := 0.12; bgB := 0.15;
    bdR := 0.24; bdG := 0.26; bdB := 0.32;
    pkR := 0.72; pkG := 0.77; pkB := 0.85;
    zeroR := 0.52; zeroG := 0.57; zeroB := 0.65;
    accR := 0.376; accG := 0.647; accB := 0.980;
  end
  else
  begin
    bgR := 0.96; bgG := 0.97; bgB := 0.98;
    bdR := 0.88; bdG := 0.90; bdB := 0.93;
    pkR := 0.39; pkG := 0.45; pkB := 0.55;
    zeroR := 0.55; zeroG := 0.60; zeroB := 0.70;
    accR := 0.145; accG := 0.388; accB := 0.922;
  end;

  areaX := TFtDrawingArea(Sender).X;
  areaY := TFtDrawingArea(Sender).Y;
  viewW := TFtDrawingArea(Sender).Width;
  viewH := TFtDrawingArea(Sender).Height;

  // 1. Background frame: subtle rounded card
  Canvas.DrawRoundedRect(areaX, areaY, viewW, viewH, 6.0, bgR, bgG, bgB, 1.0);
  Canvas.DrawRoundedRectOutline(areaX, areaY, viewW, viewH, 6.0, 1.0, bdR, bdG, bdB, 1.0);

  // 2. Guide lines
  lineY := areaY + (viewH * 0.25);
  Canvas.DrawLine(areaX + 8, lineY, areaX + viewW - 8, lineY, 1.0, bdR, bdG, bdB, 0.6);
  lineY := areaY + (viewH * 0.50);
  Canvas.DrawLine(areaX + 8, lineY, areaX + viewW - 8, lineY, 1.0, bdR, bdG, bdB, 0.6);
  lineY := areaY + (viewH * 0.75);
  Canvas.DrawLine(areaX + 8, lineY, areaX + viewW - 8, lineY, 1.0, bdR, bdG, bdB, 0.6);

  if FPrimaryTask = nil then Exit;

  FPrimaryTask.GetSpeedHistory(history, count);
  peakVal := FPrimaryTask.PeakSpeedBytesSec;
  if peakVal < 1024.0 then peakVal := 1024.0;
  maxScale := peakVal * 1.15; // 15% headroom above peak

  // Peak metric text in top-left
  peakLabel := Format('Peak: %s', [FPrimaryTask.FormatPeakSpeed()]);
  Canvas.DrawText(areaX + 12, areaY + 14, peakLabel, pkR, pkG, pkB);

  // 0 B/s baseline text in bottom-left
  Canvas.DrawText(areaX + 12, areaY + viewH - 18, '0 B/s', zeroR, zeroG, zeroB);

  if count <= 1 then
  begin
    if count = 1 then
    begin
      py1 := (areaY + viewH - 8) - ((history[0] / maxScale) * (viewH - 24));
      Canvas.DrawLine(areaX + 8, py1, areaX + viewW - 8, py1, 1.5, accR, accG, accB, 0.8);
      Canvas.DrawCircle(areaX + viewW - 12, py1, 3.5, accR, accG, accB, 1.0);
    end;
    Exit;
  end;

  dx := (viewW - 24.0) / (count - 1);

  // 3. Area fill under waveform
  for i := 0 to count - 2 do
  begin
    px1 := areaX + 12.0 + (i * dx);
    px2 := areaX + 12.0 + ((i + 1) * dx);
    py1 := (areaY + viewH - 8.0) - ((history[i] / maxScale) * (viewH - 24.0));
    py2 := (areaY + viewH - 8.0) - ((history[i + 1] / maxScale) * (viewH - 24.0));

    colX := px1;
    colW := px2 - px1 + 0.5;
    colY := (py1 + py2) / 2.0;
    colH := (areaY + viewH - 8.0) - colY;
    if colH > 0 then
      Canvas.DrawRect(Trunc(colX), Trunc(colY), Round(colW), Round(colH), accR, accG, accB, 0.15);
  end;

  // 4. Waveform stroke line
  for i := 0 to count - 2 do
  begin
    px1 := areaX + 12.0 + (i * dx);
    px2 := areaX + 12.0 + ((i + 1) * dx);
    py1 := (areaY + viewH - 8.0) - ((history[i] / maxScale) * (viewH - 24.0));
    py2 := (areaY + viewH - 8.0) - ((history[i + 1] / maxScale) * (viewH - 24.0));

    Canvas.DrawLine(px1, py1, px2, py2, 2.0, accR, accG, accB, 1.0);
  end;

  // 5. Pulsing live point indicator at the latest sample
  px2 := areaX + 12.0 + ((count - 1) * dx);
  py2 := (areaY + viewH - 8.0) - ((history[count - 1] / maxScale) * (viewH - 24.0));
  Canvas.DrawCircle(px2, py2, 5.0, accR, accG, accB, 0.25);
  Canvas.DrawCircle(px2, py2, 3.0, accR, accG, accB, 1.0);
end;

procedure TFileOperationsDialog.UpdateFromTasks(ATasks: TFPList);
var
  activeCount, i: Integer;
  t: TFileOperationTask;
  hasConflict: Boolean;
begin
  if ATasks = nil then Exit;

  activeCount := ATasks.Count;

  FPrimaryTask := nil;
  FSecondaryTask := nil;
  FConflictTask := nil;
  hasConflict := False;

  // Find primary and secondary tasks
  if activeCount > 0 then
    FPrimaryTask := TFileOperationTask(ATasks[0]);
  if activeCount > 1 then
    FSecondaryTask := TFileOperationTask(ATasks[1]);

  // Check for any task waiting for collision resolution
  for i := 0 to activeCount - 1 do
  begin
    t := TFileOperationTask(ATasks[i]);
    if t.Status = fosWaitingCollision then
    begin
      FConflictTask := t;
      hasConflict := True;
      Break;
    end;
  end;

  // Update Conflict Card
  if (FCardConflict <> nil) and hasConflict and (FConflictTask <> nil) then
  begin
    FCardConflict.Visible := True;
    if FCardPrimary <> nil then FCardPrimary.Visible := False; // Do not overlap with primary card!
    if FLblConflictTitle <> nil then
      FLblConflictTitle.Text := Format('File conflict: "%s"', [ExtractFileName(FConflictTask.ConflictTarget)]);
    if FLblConflictDetail <> nil then
      FLblConflictDetail.Text := Format('Destination "%s" already contains a file with this name.',
                                        [ExtractFileName(FConflictTask.ConflictTarget)]);
  end
  else if FCardConflict <> nil then
  begin
    FCardConflict.Visible := False;
  end;

  // Update Primary Task Card
  if (FPrimaryTask <> nil) and not hasConflict then
  begin
    if FCardPrimary <> nil then FCardPrimary.Visible := True;

    if FLblPrimaryTitle <> nil then
      FLblPrimaryTitle.Text := Format('%s (%s)', [FPrimaryTask.FormatCurrentOperation(),
                                                  ExtractFileName(FPrimaryTask.Destination)]);

    if FLblPrimaryPercent <> nil then
      FLblPrimaryPercent.Text := Format('%d%%', [FPrimaryTask.PercentComplete()]);

    if FLblPrimaryCurrentFile <> nil then
    begin
      if FPrimaryTask.CurrentFile <> '' then
        FLblPrimaryCurrentFile.Text := FPrimaryTask.CurrentFile
      else
        FLblPrimaryCurrentFile.Text := 'Preparing...';
    end;

    if FPbPrimary <> nil then
    begin
      if FPrimaryTask.Status = fosCompleted then
        FPbPrimary.Value := 100.0
      else
        FPbPrimary.Value := FPrimaryTask.ProgressFraction() * 100.0;
    end;

    if FLblPrimaryStats <> nil then
    begin
      if FPrimaryTask.Status = fosCompleted then
        FLblPrimaryStats.Text := Format('Processed %d item(s) successfully', [FPrimaryTask.FilesProcessed])
      else if FPrimaryTask.Status = fosFailed then
        FLblPrimaryStats.Text := 'Failed: ' + FPrimaryTask.ErrorMessage
      else if FPrimaryTask.Status = fosCancelled then
        FLblPrimaryStats.Text := 'Cancelled'
      else if FPrimaryTask.Status = fosPaused then
        FLblPrimaryStats.Text := 'Paused'
      else if FPrimaryTask.Status = fosScanning then
        FLblPrimaryStats.Text := 'Scanning files...'
      else if FPrimaryTask.Status = fosWaitingCollision then
        FLblPrimaryStats.Text := 'Waiting for collision resolution...'
      else
        FLblPrimaryStats.Text := Format('%s • %s • %s', [FPrimaryTask.FormatProcessedSize(),
                                                         FPrimaryTask.FormatSpeed(),
                                                         FPrimaryTask.FormatRemainingTime()]);
    end;

    if FDetailsExpanded and (FPrimaryTask <> nil) then
    begin
      if FLblMetricRemainingBytes <> nil then
        FLblMetricRemainingBytes.Text := Format('Remaining: %s', [FPrimaryTask.FormatRemainingBytes()]);
      if FLblMetricRemainingItems <> nil then
        FLblMetricRemainingItems.Text := Format('Items remaining: %s', [FPrimaryTask.FormatRemainingItems()]);
      if FLblMetricSpeedAverage <> nil then
        FLblMetricSpeedAverage.Text := Format('Average speed: %s', [FPrimaryTask.FormatAverageSpeed()]);
      if FLblMetricElapsedTime <> nil then
        FLblMetricElapsedTime.Text := Format('Elapsed time: %s', [FPrimaryTask.FormatElapsedTime()]);
      if FAreaSpeedGraph <> nil then
        FAreaSpeedGraph.Invalidate();
    end;

    if FBtnPrimaryPause <> nil then
    begin
      if FPrimaryTask.Status in [fosCompleted, fosFailed, fosCancelled] then
        FBtnPrimaryPause.Visible := False
      else
      begin
        FBtnPrimaryPause.Visible := True;
        if FPrimaryTask.Status = fosPaused then
          FBtnPrimaryPause.Text := 'Resume'
        else
          FBtnPrimaryPause.Text := 'Pause';
      end;
    end;

    if FBtnPrimaryCancel <> nil then
      FBtnPrimaryCancel.Visible := not (FPrimaryTask.Status in [fosCompleted, fosFailed, fosCancelled]);
  end
  else
  begin
    if FCardPrimary <> nil then FCardPrimary.Visible := False;
  end;

  // Update Secondary Task Card
  if FSecondaryTask <> nil then
  begin
    if FCardSecondary <> nil then FCardSecondary.Visible := True;

    if FLblSecondaryTitle <> nil then
      FLblSecondaryTitle.Text := Format('%s (%s)', [FSecondaryTask.FormatCurrentOperation(),
                                                    ExtractFileName(FSecondaryTask.Destination)]);

    if FLblSecondaryPercent <> nil then
      FLblSecondaryPercent.Text := Format('%d%%', [FSecondaryTask.PercentComplete()]);

    if FLblSecondaryCurrentFile <> nil then
    begin
      if FSecondaryTask.CurrentFile <> '' then
        FLblSecondaryCurrentFile.Text := FSecondaryTask.CurrentFile
      else
        FLblSecondaryCurrentFile.Text := 'Queued...';
    end;

    if FPbSecondary <> nil then
    begin
      if FSecondaryTask.Status = fosCompleted then
        FPbSecondary.Value := 100.0
      else
        FPbSecondary.Value := FSecondaryTask.ProgressFraction() * 100.0;
    end;

    if FLblSecondaryStats <> nil then
    begin
      if FSecondaryTask.Status = fosCompleted then
        FLblSecondaryStats.Text := Format('Processed %d item(s) successfully', [FSecondaryTask.FilesProcessed])
      else if FSecondaryTask.Status = fosFailed then
        FLblSecondaryStats.Text := 'Failed: ' + FSecondaryTask.ErrorMessage
      else if FSecondaryTask.Status = fosCancelled then
        FLblSecondaryStats.Text := 'Cancelled'
      else if FSecondaryTask.Status = fosPaused then
        FLblSecondaryStats.Text := 'Paused'
      else if FSecondaryTask.Status = fosPending then
        FLblSecondaryStats.Text := 'Queued'
      else
        FLblSecondaryStats.Text := Format('%s • %s • %s', [FSecondaryTask.FormatProcessedSize(),
                                                           FSecondaryTask.FormatSpeed(),
                                                           FSecondaryTask.FormatRemainingTime()]);
    end;

    if FBtnSecondaryPause <> nil then
    begin
      if FSecondaryTask.Status in [fosCompleted, fosFailed, fosCancelled] then
        FBtnSecondaryPause.Visible := False
      else
      begin
        FBtnSecondaryPause.Visible := True;
        if FSecondaryTask.Status = fosPaused then
          FBtnSecondaryPause.Text := 'Resume'
        else
          FBtnSecondaryPause.Text := 'Pause';
      end;
    end;

    if FBtnSecondaryCancel <> nil then
      FBtnSecondaryCancel.Visible := not (FSecondaryTask.Status in [fosCompleted, fosFailed, fosCancelled]);
  end
  else
  begin
    if FCardSecondary <> nil then FCardSecondary.Visible := False;
  end;

  // Window size adaptation: adjust height and card positions
  AdjustWindowDimensions();

  // Overall footer summary
  if FLblOverallSummary <> nil then
  begin
    if activeCount > 0 then
      FLblOverallSummary.Text := Format('%d active task(s)', [activeCount])
    else
      FLblOverallSummary.Text := 'All operations completed';
  end;
end;

{ TFileOperationsManager }

constructor TFileOperationsManager.Create(const ACustomSocketName: string = '');
begin
  inherited Create();
  FTasks := TFPList.Create();
  FCompletedCount := 0;
  FIdleTicks := 0;
  FRunning := False;

  FServer := TFileOpsIpcServer.Create(ACustomSocketName);
  FServer.OnMessage := @HandleIpcMessage;
  FServer.Start();

  FDialog := TFileOperationsDialog.Create();
end;

destructor TFileOperationsManager.Destroy();
var
  i: Integer;
  t: TFileOperationTask;
begin
  Stop();
  if FTasks <> nil then
  begin
    for i := FTasks.Count - 1 downto 0 do
    begin
      t := TFileOperationTask(FTasks[i]);
      if t.WorkerThread <> nil then
      begin
        t.WorkerThread.Cancel();
        t.WorkerThread.WaitFor();
        t.WorkerThread.Free();
      end;
      t.Free();
    end;
    FreeAndNil(FTasks);
  end;

  if FDialog <> nil then
    FreeAndNil(FDialog);

  if FServer <> nil then
    FreeAndNil(FServer);

  inherited Destroy();
end;

function TFileOperationsManager.Enqueue(const AOpType: string;
  const ASources: array of string; const ADestination: string;
  const ACollision: string = 'prompt'): string;
var
  taskId: string;
  task: TFileOperationTask;
  worker: TFileOperationWorkerThread;
begin
  taskId := 'job-' + IntToStr(GetTickCount64()) + '-' + IntToStr(Random(100000));
  task := TFileOperationTask.Create(taskId, StringToFileOpType(AOpType),
                                    ASources, ADestination,
                                    StringToCollisionResolution(ACollision));
  FTasks.Add(task);

  worker := TFileOperationWorkerThread.Create(task);
  task.WorkerThread := worker;

  StartPendingTasks();

  if FDialog <> nil then
  begin
    FDialog.UpdateFromTasks(FTasks);
    FDialog.Show();
    FDialog.BringToFront();
  end;

  Result := taskId;
end;

procedure TFileOperationsManager.ControlTask(const AId, AAction: string);
var
  i: Integer;
  t: TFileOperationTask;
  act: string;
begin
  act := LowerCase(Trim(AAction));
  for i := 0 to FTasks.Count - 1 do
  begin
    t := TFileOperationTask(FTasks[i]);
    if t.Id = AId then
    begin
      if t.WorkerThread <> nil then
      begin
        if act = 'pause' then
          t.WorkerThread.Pause()
        else if act = 'resume' then
          t.WorkerThread.Resume()
        else if act = 'cancel' then
          t.WorkerThread.Cancel();
      end;
      Break;
    end;
  end;
end;

procedure TFileOperationsManager.ResolveTask(const AId, AResolution: string; AApplyAll: Boolean);
var
  i: Integer;
  t: TFileOperationTask;
begin
  for i := 0 to FTasks.Count - 1 do
  begin
    t := TFileOperationTask(FTasks[i]);
    if t.Id = AId then
    begin
      if t.WorkerThread <> nil then
        t.WorkerThread.ResolveConflict(StringToCollisionResolution(AResolution), AApplyAll);
      Break;
    end;
  end;
end;

procedure TFileOperationsManager.HandleIpcMessage(Sender: TObject; AClientFd: cint; AMsg: TFileOpsIpcMessage);
var
  taskId: string;
  sourcesArr: array of string;
  i: Integer;
  reply: TFileOpsIpcMessage;
begin
  if AMsg = nil then Exit;

  if AMsg.Cmd = 'enqueue' then
  begin
    SetLength(sourcesArr, AMsg.Sources.Count);
    for i := 0 to AMsg.Sources.Count - 1 do
      sourcesArr[i] := AMsg.Sources[i];

    taskId := Enqueue(AMsg.OpType, sourcesArr, AMsg.Destination, AMsg.Collision);

    reply := TFileOpsIpcMessage.Create();
    try
      reply.Evt := 'enqueued';
      reply.Id := taskId;
      reply.Success := True;
      FServer.SendTo(AClientFd, reply.ToJSON());
    finally
      reply.Free();
    end;
  end
  else if AMsg.Cmd = 'control' then
  begin
    ControlTask(AMsg.Id, AMsg.Action);
  end
  else if AMsg.Cmd = 'resolve' then
  begin
    ResolveTask(AMsg.Id, AMsg.Resolution, AMsg.ApplyAll);
  end;
end;

procedure TFileOperationsManager.StartPendingTasks();
var
  runningCount, i: Integer;
  t: TFileOperationTask;
begin
  runningCount := 0;
  for i := 0 to FTasks.Count - 1 do
  begin
    t := TFileOperationTask(FTasks[i]);
    if t.Status in [fosScanning, fosRunning, fosPaused, fosWaitingCollision] then
      Inc(runningCount);
  end;

  // Maintain up to 2 concurrent worker threads
  for i := 0 to FTasks.Count - 1 do
  begin
    if runningCount >= 2 then Break;
    t := TFileOperationTask(FTasks[i]);
    if (t.Status = fosPending) and (t.WorkerThread <> nil) then
    begin
      t.WorkerThread.Start();
      Inc(runningCount);
    end;
  end;
end;

procedure TFileOperationsManager.HandleTaskComplete(ATask: TFileOperationTask);
var
  reply: TFileOpsIpcMessage;
  titleStr, bodyStr: string;
begin
  // Send IPC event to any observing clients
  reply := TFileOpsIpcMessage.Create();
  try
    reply.Evt := 'complete';
    reply.Id := ATask.Id;
    reply.OpType := FileOpTypeToString(ATask.OpType);
    reply.Destination := ATask.Destination;
    reply.Count := ATask.FilesProcessed;

    if ATask.Status = fosCompleted then
    begin
      reply.Success := True;
      reply.Status := 'completed';
      titleStr := 'File Operation Completed';
      bodyStr := Format('Successfully processed %d item(s)', [ATask.FilesProcessed]);
      TFileOpsNotificationHelper.SendNotification(titleStr, bodyStr, 'system-file-manager');
    end
    else if ATask.Status = fosCancelled then
    begin
      reply.Success := False;
      reply.Status := 'cancelled';
      reply.Error := 'Operation cancelled by user';
    end
    else
    begin
      reply.Success := False;
      reply.Status := 'failed';
      reply.Error := ATask.ErrorMessage;
      titleStr := 'File Operation Failed';
      bodyStr := ATask.ErrorMessage;
      TFileOpsNotificationHelper.SendNotification(titleStr, bodyStr, 'dialog-error');
    end;

    FServer.Broadcast(reply.ToJSON());
  finally
    reply.Free();
  end;
end;

procedure TFileOperationsManager.CleanupFinishedTasks();
var
  i: Integer;
  t: TFileOperationTask;
  nowTick: QWord;
begin
  nowTick := GetTickCount64();
  for i := FTasks.Count - 1 downto 0 do
  begin
    t := TFileOperationTask(FTasks[i]);
    if t.Status in [fosCompleted, fosFailed, fosCancelled] then
    begin
      if t.CompletedTime = 0 then
      begin
        t.CompletedTime := nowTick;
        HandleTaskComplete(t);
        if t.WorkerThread <> nil then
        begin
          t.WorkerThread.WaitFor();
          t.WorkerThread.Free();
          t.WorkerThread := nil;
        end;
      end
      else if (t.Status = fosCompleted) and ((nowTick - t.CompletedTime) >= 4000) then
      begin
        FTasks.Delete(i);
        t.Free();
        Inc(FCompletedCount);
      end;
      // Note: Failed tasks are kept so the error message remains visible until closed
    end;
  end;

  // Once all tasks have completed and dwell time elapsed with no remaining errors, hide dialog
  if (FTasks.Count = 0) and (FCompletedCount > 0) and (FDialog <> nil) and FDialog.Visible then
    FDialog.Hide();
end;

procedure TFileOperationsManager.BroadcastTaskProgress();
var
  i: Integer;
  t: TFileOperationTask;
  msg: TFileOpsIpcMessage;
begin
  for i := 0 to FTasks.Count - 1 do
  begin
    t := TFileOperationTask(FTasks[i]);
    if t.Status in [fosScanning, fosRunning, fosPaused, fosWaitingCollision] then
    begin
      msg := TFileOpsIpcMessage.Create();
      try
        msg.Evt := 'progress';
        msg.Id := t.Id;
        msg.OpType := FileOpTypeToString(t.OpType);
        msg.Destination := t.Destination;
        msg.BytesCopied := t.BytesProcessed;
        msg.TotalBytes := t.TotalBytes;
        msg.Speed := t.SpeedBytesSec;
        msg.Eta := t.EtaSeconds;
        msg.CurrentFile := t.CurrentFile;
        msg.Status := FileOpStatusToString(t.Status);
        FServer.Broadcast(msg.ToJSON());
      finally
        msg.Free();
      end;
    end;
  end;
end;

procedure TFileOperationsManager.Tick();
begin
  // Poll IPC network events
  if FServer <> nil then
    FServer.Poll();

  // Process worker thread completions and queue
  CleanupFinishedTasks();
  StartPendingTasks();
  BroadcastTaskProgress();

  // Update dialog UI
  if FDialog <> nil then
    FDialog.UpdateFromTasks(FTasks);

  // Handle idle timeout shutdown if empty for 10 seconds (200 ticks * 50ms)
  if FTasks.Count = 0 then
  begin
    Inc(FIdleTicks);
    if (FIdleTicks > 200) and not FDialog.Visible then
    begin
      FtApp().Terminate();
    end;
  end
  else
    FIdleTicks := 0;
end;

procedure TFileOperationsManager.Run();
begin
  FRunning := True;
  if Assigned(ft_set_timer) then
    ft_set_timer(50, @OperationsTimerCallback, Self);
  FtApp().Run();
end;

procedure TFileOperationsManager.Stop();
begin
  FRunning := False;
  if Assigned(ft_set_timer) then
    ft_set_timer(0, nil, nil);
end;

end.
