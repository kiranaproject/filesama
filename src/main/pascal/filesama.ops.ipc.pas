// filesama.ops.ipc.pas — abstract UNIX domain socket IPC for file operations
// Copyright (c) 2026 Dio Affriza — SPDX-License-Identifier: MPL-2.0

unit FileSama.Ops.Ipc;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, BaseUnix, Sockets, fpjson, jsonparser;

type
  TFileOpsIpcMessage = class
  public
    Cmd         : string;
    Evt         : string;
    Id          : string;
    OpType      : string;
    Sources     : TStringList;
    Destination : string;
    Collision   : string;
    Action      : string;
    Resolution  : string;
    ApplyAll    : Boolean;
    BytesCopied : Int64;
    TotalBytes  : Int64;
    Speed       : Double;
    Eta         : Integer;
    CurrentFile : string;
    Status      : string;
    Success     : Boolean;
    Error       : string;
    Count       : Integer;

    constructor Create();
    destructor Destroy(); override;

    function ToJSON(): string;
    class function FromJSON(const AStr: string): TFileOpsIpcMessage;
  end;

  TFileOpsIpcMessageEvent = procedure(Sender: TObject; AClientFd: cint; AMsg: TFileOpsIpcMessage) of object;

  { TFileOpsIpcServer — Abstract UNIX domain socket IPC host }
  TFileOpsIpcServer = class
  private
    FSocket     : cint;
    FBound      : Boolean;
    FClients    : TFPList; // list of PtrInt (file descriptors)
    FBuffers    : TFPList; // list of TStringList (per-client receive line buffer)
    FSockName   : string;
    FLastCompleteMsg: string;
    FOnMessage  : TFileOpsIpcMessageEvent;

    procedure CloseClient(AIndex: Integer);
  public
    constructor Create(const ACustomName: string = '');
    destructor Destroy(); override;

    function  Start(): Boolean;
    procedure Stop();
    procedure Poll();
    procedure Broadcast(const ALine: string);
    procedure SendTo(AClientFd: cint; const ALine: string);

    property Bound: Boolean read FBound;
    property SocketFd: cint read FSocket;
    property OnMessage: TFileOpsIpcMessageEvent read FOnMessage write FOnMessage;
  end;

  { TFileOpsIpcClient — Client to send operations to the operations host }
  TFileOpsIpcClient = class
  private
    FSocket   : cint;
    FConnected: Boolean;
    FSockName : string;
    FRcvBuffer: string;
  public
    constructor Create(const ACustomName: string = '');
    destructor Destroy(); override;

    function  Connect(): Boolean;
    procedure Disconnect();
    function  EnsureServerRunning(const AAppPath: string = ''): Boolean;
    function  SendLine(const ALine: string): Boolean;
    function  ReadMessage(out AMsg: TFileOpsIpcMessage): Boolean;

    function  EnqueueOperation(const AOpType: string; const ASources: array of string;
                               const ADestination: string; const ACollision: string = 'prompt'): string;
    function  SendControl(const AId, AAction: string): Boolean;
    function  SendResolution(const AId, AResolution: string; AApplyAll: Boolean): Boolean;

    property Connected: Boolean read FConnected;
    property SocketFd: cint read FSocket;
  end;

function GetAbstractOpsSocketName(): string;

implementation

function GetAbstractOpsSocketName(): string;
begin
  Result := 'filesama-ops-' + IntToStr(fpGetUID());
end;

{ TFileOpsIpcMessage }

constructor TFileOpsIpcMessage.Create();
begin
  inherited Create();
  Sources := TStringList.Create();
  Collision := 'prompt';
  ApplyAll := False;
  BytesCopied := 0;
  TotalBytes := 0;
  Speed := 0.0;
  Eta := 0;
  Success := True;
  Count := 0;
end;

destructor TFileOpsIpcMessage.Destroy();
begin
  if Sources <> nil then
    FreeAndNil(Sources);
  inherited Destroy();
end;

function TFileOpsIpcMessage.ToJSON(): string;
var
  obj: TJSONObject;
  arr: TJSONArray;
  i: Integer;
begin
  obj := TJSONObject.Create();
  try
    if Cmd <> '' then obj.Add('cmd', Cmd);
    if Evt <> '' then obj.Add('event', Evt);
    if Id <> '' then obj.Add('id', Id);
    if OpType <> '' then obj.Add('op_type', OpType);
    if Destination <> '' then obj.Add('destination', Destination);
    if Collision <> '' then obj.Add('collision', Collision);
    if Action <> '' then obj.Add('action', Action);
    if Resolution <> '' then obj.Add('resolution', Resolution);
    if ApplyAll then obj.Add('apply_all', True);
    if BytesCopied > 0 then obj.Add('bytes', BytesCopied);
    if TotalBytes > 0 then obj.Add('total', TotalBytes);
    if Speed > 0.0 then obj.Add('speed', Speed);
    if Eta > 0 then obj.Add('eta', Eta);
    if CurrentFile <> '' then obj.Add('file', CurrentFile);
    if Status <> '' then obj.Add('status', Status);
    obj.Add('success', Success);
    if Error <> '' then obj.Add('error', Error);
    if Count > 0 then obj.Add('count', Count);

    if (Sources <> nil) and (Sources.Count > 0) then
    begin
      arr := TJSONArray.Create();
      for i := 0 to Sources.Count - 1 do
        arr.Add(Sources[i]);
      obj.Add('sources', arr);
    end;

    Result := obj.AsJSON;
  finally
    obj.Free();
  end;
end;

class function TFileOpsIpcMessage.FromJSON(const AStr: string): TFileOpsIpcMessage;
var
  parser: TJSONParser;
  data: TJSONData;
  obj: TJSONObject;
  arr: TJSONArray;
  i: Integer;
begin
  Result := TFileOpsIpcMessage.Create();
  if Trim(AStr) = '' then Exit;

  try
    parser := TJSONParser.Create(AStr);
    try
      data := parser.Parse();
      try
        if (data <> nil) and (data.JSONType = jtObject) then
        begin
          obj := TJSONObject(data);
          Result.Cmd := obj.Get('cmd', '');
          Result.Evt := obj.Get('event', '');
          Result.Id := obj.Get('id', '');
          Result.OpType := obj.Get('op_type', '');
          Result.Destination := obj.Get('destination', '');
          Result.Collision := obj.Get('collision', 'prompt');
          Result.Action := obj.Get('action', '');
          Result.Resolution := obj.Get('resolution', '');
          Result.ApplyAll := obj.Get('apply_all', False);
          Result.BytesCopied := obj.Get('bytes', Int64(0));
          Result.TotalBytes := obj.Get('total', Int64(0));
          Result.Speed := obj.Get('speed', 0.0);
          Result.Eta := obj.Get('eta', 0);
          Result.CurrentFile := obj.Get('file', '');
          Result.Status := obj.Get('status', '');
          Result.Success := obj.Get('success', True);
          Result.Error := obj.Get('error', '');
          Result.Count := obj.Get('count', 0);

          if obj.IndexOfName('sources') >= 0 then
          begin
            arr := obj.Arrays['sources'];
            for i := 0 to arr.Count - 1 do
              Result.Sources.Add(arr.Strings[i]);
          end;
        end;
      finally
        data.Free();
      end;
    finally
      parser.Free();
    end;
  except
    on E: Exception do
      Result.Error := E.Message;
  end;
end;

{ TFileOpsIpcServer }

constructor TFileOpsIpcServer.Create(const ACustomName: string = '');
begin
  inherited Create();
  FSocket := -1;
  FBound := False;
  FClients := TFPList.Create();
  FBuffers := TFPList.Create();
  if ACustomName <> '' then
    FSockName := ACustomName
  else
    FSockName := GetAbstractOpsSocketName();
end;

destructor TFileOpsIpcServer.Destroy();
begin
  Stop();
  if FClients <> nil then
    FreeAndNil(FClients);
  if FBuffers <> nil then
    FreeAndNil(FBuffers);
  inherited Destroy();
end;

function TFileOpsIpcServer.Start(): Boolean;
var
  addr: sockaddr_un;
  addrLen: tsocklen;
  flags: cint;
begin
  Result := False;
  if FBound then Exit(True);

  {$IFDEF UNIX}
  fpSignal(SIGPIPE, SignalHandler(SIG_IGN));
  {$ENDIF}

  FSocket := fpSocket(AF_UNIX, SOCK_STREAM, 0);
  if FSocket < 0 then Exit(False);

  FillChar(addr, SizeOf(addr), 0);
  addr.sun_family := AF_UNIX;
  addr.sun_path[0] := #0; // Abstract namespace
  Move(FSockName[1], addr.sun_path[1], Length(FSockName));
  addrLen := SizeOf(addr.sun_family) + 1 + Length(FSockName);

  if fpBind(FSocket, @addr, addrLen) <> 0 then
  begin
    fpClose(FSocket);
    FSocket := -1;
    Exit(False);
  end;

  if fpListen(FSocket, 16) <> 0 then
  begin
    fpClose(FSocket);
    FSocket := -1;
    Exit(False);
  end;

  // Make non-blocking
  flags := fpFcntl(FSocket, F_GETFL, 0);
  if flags >= 0 then
    fpFcntl(FSocket, F_SETFL, flags or O_NONBLOCK);

  FBound := True;
  Result := True;
end;

procedure TFileOpsIpcServer.CloseClient(AIndex: Integer);
var
  fd: cint;
  sList: TStringList;
begin
  if (AIndex >= 0) and (AIndex < FClients.Count) then
  begin
    fd := cint(PtrInt(FClients[AIndex]));
    fpClose(fd);
    FClients.Delete(AIndex);
    sList := TStringList(FBuffers[AIndex]);
    sList.Free();
    FBuffers.Delete(AIndex);
  end;
end;

procedure TFileOpsIpcServer.Stop();
var
  i: Integer;
begin
  for i := FClients.Count - 1 downto 0 do
    CloseClient(i);

  if FSocket >= 0 then
  begin
    fpClose(FSocket);
    FSocket := -1;
  end;
  FBound := False;
end;

procedure TFileOpsIpcServer.Poll();
var
  rfds: TFDSet;
  tv: TimeVal;
  maxFd, i, ret: Integer;
  clientFd: cint;
  buf: array[0..4095] of Char;
  bytesRead: TSsize;
  sList: TStringList;
  accText, lineStr: string;
  nlPos: Integer;
  msg: TFileOpsIpcMessage;
begin
  if not FBound or (FSocket < 0) then Exit;

  fpFD_ZERO(rfds);
  fpFD_SET(FSocket, rfds);
  maxFd := FSocket;

  for i := 0 to FClients.Count - 1 do
  begin
    clientFd := cint(PtrInt(FClients[i]));
    fpFD_SET(clientFd, rfds);
    if clientFd > maxFd then
      maxFd := clientFd;
  end;

  tv.tv_sec := 0;
  tv.tv_usec := 0; // immediate non-blocking poll
  ret := fpSelect(maxFd + 1, @rfds, nil, nil, @tv);
  if ret <= 0 then Exit;

  // Check new incoming connections
  if fpFD_ISSET(FSocket, rfds) <> 0 then
  begin
    clientFd := fpAccept(FSocket, nil, nil);
    if clientFd >= 0 then
    begin
      // Non-blocking client
      i := fpFcntl(clientFd, F_GETFL, 0);
      if i >= 0 then
        fpFcntl(clientFd, F_SETFL, i or O_NONBLOCK);
      FClients.Add(Pointer(PtrInt(clientFd)));
      FBuffers.Add(TStringList.Create());
      if FLastCompleteMsg <> '' then
        SendTo(clientFd, FLastCompleteMsg);
    end;
  end;

  // Check read on clients
  for i := FClients.Count - 1 downto 0 do
  begin
    clientFd := cint(PtrInt(FClients[i]));
    if fpFD_ISSET(clientFd, rfds) <> 0 then
    begin
      bytesRead := fpRecv(clientFd, @buf[0], SizeOf(buf) - 1, 0);
      if bytesRead <= 0 then
      begin
        CloseClient(i);
        Continue;
      end;

      buf[bytesRead] := #0;
      sList := TStringList(FBuffers[i]);
      if sList.Count = 0 then
        sList.Add('');
      accText := sList[0] + string(buf);

      // Process newline-separated lines
      repeat
        nlPos := Pos(#10, accText);
        if nlPos > 0 then
        begin
          lineStr := Copy(accText, 1, nlPos - 1);
          Delete(accText, 1, nlPos);
          if (Length(lineStr) > 0) and (lineStr[Length(lineStr)] = #13) then
            SetLength(lineStr, Length(lineStr) - 1);

          lineStr := Trim(lineStr);
          if lineStr <> '' then
          begin
            msg := TFileOpsIpcMessage.FromJSON(lineStr);
            try
              if Assigned(FOnMessage) then
                FOnMessage(Self, clientFd, msg);
            finally
              msg.Free();
            end;
          end;
        end;
      until nlPos <= 0;

      sList[0] := accText;
    end;
  end;
end;

procedure TFileOpsIpcServer.SendTo(AClientFd: cint; const ALine: string);
const
  MSG_NOSIGNAL = $4000;
var
  payload: string;
begin
  if AClientFd < 0 then Exit;
  payload := ALine + #10;
  fpSend(AClientFd, @payload[1], Length(payload), MSG_NOSIGNAL);
end;

procedure TFileOpsIpcServer.Broadcast(const ALine: string);
var
  i: Integer;
  clientFd: cint;
begin
  if Pos('"complete"', ALine) > 0 then
    FLastCompleteMsg := ALine;

  for i := FClients.Count - 1 downto 0 do
  begin
    clientFd := cint(PtrInt(FClients[i]));
    SendTo(clientFd, ALine);
  end;
end;

{ TFileOpsIpcClient }

constructor TFileOpsIpcClient.Create(const ACustomName: string = '');
begin
  inherited Create();
  FSocket := -1;
  FConnected := False;
  FRcvBuffer := '';
  if ACustomName <> '' then
    FSockName := ACustomName
  else
    FSockName := GetAbstractOpsSocketName();
end;

destructor TFileOpsIpcClient.Destroy();
begin
  Disconnect();
  inherited Destroy();
end;

function TFileOpsIpcClient.Connect(): Boolean;
var
  addr: sockaddr_un;
  addrLen: tsocklen;
begin
  Result := False;
  if FConnected then Exit(True);

  {$IFDEF UNIX}
  fpSignal(SIGPIPE, SignalHandler(SIG_IGN));
  {$ENDIF}

  FSocket := fpSocket(AF_UNIX, SOCK_STREAM, 0);
  if FSocket < 0 then Exit(False);

  FillChar(addr, SizeOf(addr), 0);
  addr.sun_family := AF_UNIX;
  addr.sun_path[0] := #0;
  Move(FSockName[1], addr.sun_path[1], Length(FSockName));
  addrLen := SizeOf(addr.sun_family) + 1 + Length(FSockName);

  if fpConnect(FSocket, @addr, addrLen) = 0 then
  begin
    FConnected := True;
    Result := True;
  end
  else
  begin
    fpClose(FSocket);
    FSocket := -1;
  end;
end;

procedure TFileOpsIpcClient.Disconnect();
begin
  if FSocket >= 0 then
  begin
    fpClose(FSocket);
    FSocket := -1;
  end;
  FConnected := False;
  FRcvBuffer := '';
end;

function TFileOpsIpcClient.EnsureServerRunning(const AAppPath: string = ''): Boolean;
var
  binPath: string;
  pid: TPid;
  argv: array[0..2] of PChar;
  arg0, arg1: string;
  i: Integer;
  devNull: cint;
begin
  if Connect() then Exit(True);

  if AAppPath <> '' then
    binPath := AAppPath
  else
  begin
    binPath := fpReadLink('/proc/self/exe');
    if (binPath = '') or not FileExists(binPath) or (ExtractFileName(binPath) <> 'filesama') then
      binPath := ParamStr(0);
    if (binPath <> '') and (not FileExists(binPath) or (ExtractFileName(binPath) <> 'filesama')) then
      binPath := ExpandFileName(binPath);
    if (ExtractFileName(binPath) <> 'filesama') or not FileExists(binPath) then
    begin
      if FileExists(ExtractFilePath(fpReadLink('/proc/self/exe')) + 'target/filesama') then
        binPath := ExtractFilePath(fpReadLink('/proc/self/exe')) + 'target/filesama'
      else if FileExists(ExtractFilePath(fpReadLink('/proc/self/exe')) + 'filesama') then
        binPath := ExtractFilePath(fpReadLink('/proc/self/exe')) + 'filesama'
      else if FileExists('/home/afumi/Documents/projects/kirana/filesama/target/filesama') then
        binPath := '/home/afumi/Documents/projects/kirana/filesama/target/filesama';
    end;
  end;

  if not FileExists(binPath) then
    Exit(False);

  arg0 := binPath;
  arg1 := '--operations';
  argv[0] := PChar(arg0);
  argv[1] := PChar(arg1);
  argv[2] := nil;

  pid := fpFork();
  if pid = 0 then
  begin
    // In child process: redirect output to log file for diagnosis
    devNull := fpOpen('/tmp/filesama-ops.log', O_WRONLY or O_CREAT or O_APPEND, 438);
    if devNull >= 0 then
    begin
      fpDup2(devNull, 1);
      fpDup2(devNull, 2);
      if devNull > 2 then fpClose(devNull);
    end;
    fpExecv(PChar(binPath), @argv[0]);
    fpExit(127);
  end
  else if pid < 0 then
  begin
    Exit(False);
  end;

  // Poll for server socket to accept connections (up to 2.5 seconds)
  for i := 1 to 50 do
  begin
    Sleep(50);
    if Connect() then
      Exit(True);
  end;

  Result := False;
end;

function TFileOpsIpcClient.SendLine(const ALine: string): Boolean;
const
  MSG_NOSIGNAL = $4000;
var
  payload: string;
begin
  Result := False;
  if not FConnected or (FSocket < 0) then Exit(False);
  payload := ALine + #10;
  Result := fpSend(FSocket, @payload[1], Length(payload), MSG_NOSIGNAL) = Length(payload);
  if not Result then
    Disconnect();
end;

function TFileOpsIpcClient.ReadMessage(out AMsg: TFileOpsIpcMessage): Boolean;
var
  rfds: TFDSet;
  tv: TimeVal;
  buf: array[0..2047] of Char;
  bytesRead: TSsize;
  nlPos: Integer;
  lineStr: string;
begin
  AMsg := nil;
  Result := False;
  if not FConnected or (FSocket < 0) then Exit(False);

  fpFD_ZERO(rfds);
  fpFD_SET(FSocket, rfds);
  tv.tv_sec := 0;
  tv.tv_usec := 0;

  if fpSelect(FSocket + 1, @rfds, nil, nil, @tv) > 0 then
  begin
    bytesRead := fpRecv(FSocket, @buf[0], SizeOf(buf) - 1, 0);
    if bytesRead > 0 then
    begin
      buf[bytesRead] := #0;
      FRcvBuffer := FRcvBuffer + string(buf);
    end
    else if bytesRead = 0 then
    begin
      Disconnect();
      Exit(False);
    end;
  end;

  nlPos := Pos(#10, FRcvBuffer);
  if nlPos > 0 then
  begin
    lineStr := Copy(FRcvBuffer, 1, nlPos - 1);
    Delete(FRcvBuffer, 1, nlPos);
    if (Length(lineStr) > 0) and (lineStr[Length(lineStr)] = #13) then
      SetLength(lineStr, Length(lineStr) - 1);

    lineStr := Trim(lineStr);
    if lineStr <> '' then
    begin
      AMsg := TFileOpsIpcMessage.FromJSON(lineStr);
      Result := (AMsg <> nil);
    end;
  end;
end;

function TFileOpsIpcClient.EnqueueOperation(const AOpType: string; const ASources: array of string;
  const ADestination: string; const ACollision: string = 'prompt'): string;
var
  msg: TFileOpsIpcMessage;
  i: Integer;
begin
  Result := '';
  if not EnsureServerRunning() then Exit('');

  msg := TFileOpsIpcMessage.Create();
  try
    msg.Cmd := 'enqueue';
    msg.Id := 'job-' + IntToStr(GetTickCount64()) + '-' + IntToStr(Random(100000));
    msg.OpType := AOpType;
    msg.Destination := ADestination;
    msg.Collision := ACollision;
    for i := Low(ASources) to High(ASources) do
      msg.Sources.Add(ASources[i]);

    if SendLine(msg.ToJSON()) then
      Result := msg.Id;
  finally
    msg.Free();
  end;
end;

function TFileOpsIpcClient.SendControl(const AId, AAction: string): Boolean;
var
  msg: TFileOpsIpcMessage;
begin
  Result := False;
  if not FConnected then Exit(False);

  msg := TFileOpsIpcMessage.Create();
  try
    msg.Cmd := 'control';
    msg.Id := AId;
    msg.Action := AAction;
    Result := SendLine(msg.ToJSON());
  finally
    msg.Free();
  end;
end;

function TFileOpsIpcClient.SendResolution(const AId, AResolution: string; AApplyAll: Boolean): Boolean;
var
  msg: TFileOpsIpcMessage;
begin
  Result := False;
  if not FConnected then Exit(False);

  msg := TFileOpsIpcMessage.Create();
  try
    msg.Cmd := 'resolve';
    msg.Id := AId;
    msg.Resolution := AResolution;
    msg.ApplyAll := AApplyAll;
    Result := SendLine(msg.ToJSON());
  finally
    msg.Free();
  end;
end;

end.
