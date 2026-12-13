// filesama.ops.ipc.pas — abstract UNIX domain socket IPC for file operations
// Copyright (c) 2026 Dio Affriza — SPDX-License-Identifier: MPL-2.0

unit FileSama.Ops.Ipc;

interface

uses
  Classes, SysUtils, StrUtils, Math, Generics.Collections, IO.Files,
  Json.Types, Json.Parser,
  Floria.DynLib, Floria.Toolkit.Types;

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
    Speed       : Float64;
    Eta         : Int32;
    CurrentFile : string;
    Status      : string;
    Success     : Boolean;
    Error       : string;
    Count       : Int32;

    constructor Create();
    destructor Destroy(); override;

    function ToJSON(): string;
    static function FromJSON(const AStr: string): TFileOpsIpcMessage;
  end;

  TFileOpsIpcMessageEvent = procedure(Sender: TObject; AClientFd: cint; AMsg: TFileOpsIpcMessage) of object;

  { TFileOpsIpcServer — Abstract UNIX domain socket IPC host }
  TFileOpsIpcServer = class
  private
    FSocket     : cint;
    FBound      : Boolean;
    FClients    : TList<cint>;
    FBuffers    : TList<string>;
    FSockName   : string;
    FLastCompleteMsg: string;
    FOnMessage  : TFileOpsIpcMessageEvent;

    procedure CloseClient(AIndex: Int32);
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

const
  AF_UNIX      = 1;
  SOCK_STREAM  = 1;
  F_GETFL      = 3;
  F_SETFL      = 4;
  O_NONBLOCK   = $0800;
  O_WRONLY     = 1;
  O_CREAT      = $0040;
  O_APPEND     = $0400;
  MSG_NOSIGNAL = $4000;
  POLLIN       = 1;
  SIGPIPE      = 13;
  SIG_IGN      = 1;

type
  TSockAddrUn = packed record
    sun_family : UInt16;
    sun_path   : array[0..107] of Byte;
  end;

  TPollFd = packed record
    fd      : cint;
    events  : cint16;
    revents : cint16;
  end;

function c_getuid(): cuint32; external 'c' name 'getuid';
function c_signal(sig: cint; handler: Int64): Int64; external 'c' name 'signal';
function c_socket(domain, stype, protocol: cint): cint; external 'c' name 'socket';
function c_bind(fd: cint; addr: Pointer; addrlen: cuint32): cint; external 'c' name 'bind';
function c_listen(fd, backlog: cint): cint; external 'c' name 'listen';
function c_accept(fd: cint; addr: Pointer; addrlen: Pointer): cint; external 'c' name 'accept';
function c_connect(fd: cint; addr: Pointer; addrlen: cuint32): cint; external 'c' name 'connect';
function c_send(fd: cint; buf: Pointer; len: csize_t; flags: cint): cssize_t; external 'c' name 'send';
function c_recv(fd: cint; buf: Pointer; len: csize_t; flags: cint): cssize_t; external 'c' name 'recv';
function c_fcntl(fd, cmd, arg: cint): cint; external 'c' name 'fcntl';
function c_poll(fds: Pointer; nfds: csize_t; timeout: cint): cint; external 'c' name 'poll';
function c_close(fd: cint): cint; external 'c' name 'close';
function c_fork(): cint; external 'c' name 'fork';
function c_setsid(): cint; external 'c' name 'setsid';
function c_open(path: PChar; flags: cint; mode: cuint32): cint; external 'c' name 'open';
function c_dup2(oldfd, newfd: cint): cint; external 'c' name 'dup2';
function c_execv(path: PChar; argv: Pointer): cint; external 'c' name 'execv';
procedure c_exit(status: cint); external 'c' name '_exit';

function GetAbstractOpsSocketName(): string;
begin
  Result := 'filesama-ops-' + IntToStr(Int64(c_getuid()));
end;

function BytesBufToString(const ABuf: array of Byte; ACount: Int32): string;
var
  sb: TStringBuilder;
  i: Int32;
begin
  sb := TStringBuilder.Create();
  try
    for i := 0 to ACount - 1 do
      sb.AppendByte(ABuf[i]);
    Result := sb.ToString();
  finally
    sb.Free();
  end;
end;

function JsonGetStr(AObj: TJSONObject; const AName, ADefault: string): string;
var
  d: TJSONData;
begin
  d := AObj.Find(AName);
  if (d <> nil) and not d.IsNull() then
    Result := d.AsString
  else
    Result := ADefault;
end;

function JsonGetInt64(AObj: TJSONObject; const AName: string; ADefault: Int64): Int64;
var
  d: TJSONData;
begin
  d := AObj.Find(AName);
  if (d <> nil) and not d.IsNull() then
    Result := d.AsInt64
  else
    Result := ADefault;
end;

function JsonGetFloat(AObj: TJSONObject; const AName: string; ADefault: Float64): Float64;
var
  d: TJSONData;
begin
  d := AObj.Find(AName);
  if (d <> nil) and not d.IsNull() then
    Result := d.AsFloat
  else
    Result := ADefault;
end;

function JsonGetBool(AObj: TJSONObject; const AName: string; ADefault: Boolean): Boolean;
var
  d: TJSONData;
begin
  d := AObj.Find(AName);
  if (d <> nil) and not d.IsNull() then
    Result := d.AsBoolean
  else
    Result := ADefault;
end;

procedure FillAbstractSockAddr(const ASockName: string; out AAddr: TSockAddrUn; out AAddrLen: cuint32);
var
  i, maxLen: Int32;
begin
  FillByte(AAddr, SizeOf(AAddr), 0);
  AAddr.sun_family := AF_UNIX;
  AAddr.sun_path[0] := 0; // Abstract namespace
  maxLen := Length(ASockName);
  if maxLen > 107 then maxLen := 107;
  for i := 0 to maxLen - 1 do
    AAddr.sun_path[1 + i] := Byte(ASockName[i]);
  AAddrLen := cuint32(SizeOf(AAddr.sun_family) + 1 + maxLen);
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
  begin
    Sources.Free();
    Sources := nil;
  end;
  inherited Destroy();
end;

function TFileOpsIpcMessage.ToJSON(): string;
var
  obj: TJSONObject;
  arr: TJSONArray;
  i: Int32;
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
    if Eta > 0 then obj.Add('eta', Int64(Eta));
    if CurrentFile <> '' then obj.Add('file', CurrentFile);
    if Status <> '' then obj.Add('status', Status);
    obj.Add('success', Success);
    if Error <> '' then obj.Add('error', Error);
    if Count > 0 then obj.Add('count', Int64(Count));

    if (Sources <> nil) and (Sources.Count > 0) then
    begin
      arr := TJSONArray.Create();
      for i := 0 to Sources.Count - 1 do
        arr.Add(Sources[i]);
      obj.Add('sources', arr);
    end;

    Result := obj.AsJSON();
  finally
    obj.Free();
  end;
end;

static function TFileOpsIpcMessage.FromJSON(const AStr: string): TFileOpsIpcMessage;
var
  parser: TJSONParser;
  data, srcNode: TJSONData;
  obj: TJSONObject;
  arr: TJSONArray;
  i: Int32;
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
          Result.Cmd := JsonGetStr(obj, 'cmd', '');
          Result.Evt := JsonGetStr(obj, 'event', '');
          Result.Id := JsonGetStr(obj, 'id', '');
          Result.OpType := JsonGetStr(obj, 'op_type', '');
          Result.Destination := JsonGetStr(obj, 'destination', '');
          Result.Collision := JsonGetStr(obj, 'collision', 'prompt');
          Result.Action := JsonGetStr(obj, 'action', '');
          Result.Resolution := JsonGetStr(obj, 'resolution', '');
          Result.ApplyAll := JsonGetBool(obj, 'apply_all', False);
          Result.BytesCopied := JsonGetInt64(obj, 'bytes', 0);
          Result.TotalBytes := JsonGetInt64(obj, 'total', 0);
          Result.Speed := JsonGetFloat(obj, 'speed', 0.0);
          Result.Eta := Int32(JsonGetInt64(obj, 'eta', 0));
          Result.CurrentFile := JsonGetStr(obj, 'file', '');
          Result.Status := JsonGetStr(obj, 'status', '');
          Result.Success := JsonGetBool(obj, 'success', True);
          Result.Error := JsonGetStr(obj, 'error', '');
          Result.Count := Int32(JsonGetInt64(obj, 'count', 0));

          srcNode := obj.Find('sources');
          if (srcNode <> nil) and (srcNode.JSONType = jtArray) then
          begin
            arr := TJSONArray(srcNode);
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
  FClients := TList<cint>.Create();
  FBuffers := TList<string>.Create();
  if ACustomName <> '' then
    FSockName := ACustomName
  else
    FSockName := GetAbstractOpsSocketName();
end;

destructor TFileOpsIpcServer.Destroy();
begin
  Stop();
  if FClients <> nil then
  begin
    FClients.Free();
    FClients := nil;
  end;
  if FBuffers <> nil then
  begin
    FBuffers.Free();
    FBuffers := nil;
  end;
  inherited Destroy();
end;

function TFileOpsIpcServer.Start(): Boolean;
var
  addr: TSockAddrUn;
  addrLen: cuint32;
  flags: cint;
begin
  Result := False;
  if FBound then Exit(True);

  c_signal(SIGPIPE, SIG_IGN);

  FSocket := c_socket(AF_UNIX, SOCK_STREAM, 0);
  if FSocket < 0 then Exit(False);

  FillAbstractSockAddr(FSockName, addr, addrLen);

  if c_bind(FSocket, @addr, addrLen) <> 0 then
  begin
    c_close(FSocket);
    FSocket := -1;
    Exit(False);
  end;

  if c_listen(FSocket, 16) <> 0 then
  begin
    c_close(FSocket);
    FSocket := -1;
    Exit(False);
  end;

  // Make non-blocking
  flags := c_fcntl(FSocket, F_GETFL, 0);
  if flags >= 0 then
    c_fcntl(FSocket, F_SETFL, flags or O_NONBLOCK);

  FBound := True;
  Result := True;
end;

procedure TFileOpsIpcServer.CloseClient(AIndex: Int32);
var
  fd: cint;
begin
  if (AIndex >= 0) and (AIndex < FClients.Count) then
  begin
    fd := FClients[AIndex];
    c_close(fd);
    FClients.Delete(AIndex);
    FBuffers.Delete(AIndex);
  end;
end;

procedure TFileOpsIpcServer.Stop();
var
  i: Int32;
begin
  for i := FClients.Count - 1 downto 0 do
    CloseClient(i);

  if FSocket >= 0 then
  begin
    c_close(FSocket);
    FSocket := -1;
  end;
  FBound := False;
end;

procedure TFileOpsIpcServer.Poll();
var
  pfds: array of TPollFd;
  nFds, i, ret: Int32;
  clientFd: cint;
  flags: cint;
  buf: array[0..4095] of Byte;
  bytesRead: cssize_t;
  accText, lineStr: string;
  nlPos: Int32;
  msg: TFileOpsIpcMessage;
begin
  if not FBound or (FSocket < 0) then Exit;

  nFds := 1 + FClients.Count;
  SetLength(pfds, nFds);
  pfds[0].fd := FSocket;
  pfds[0].events := POLLIN;
  pfds[0].revents := 0;

  for i := 0 to FClients.Count - 1 do
  begin
    pfds[1 + i].fd := FClients[i];
    pfds[1 + i].events := POLLIN;
    pfds[1 + i].revents := 0;
  end;

  ret := c_poll(@pfds[0], csize_t(nFds), 0);
  if ret <= 0 then Exit;

  // Check read on existing clients (reverse order so CloseClient indices stay valid)
  for i := FClients.Count - 1 downto 0 do
  begin
    if (pfds[1 + i].revents and POLLIN) <> 0 then
    begin
      clientFd := FClients[i];
      bytesRead := c_recv(clientFd, @buf[0], SizeOf(buf), 0);
      if bytesRead <= 0 then
      begin
        CloseClient(i);
        Continue;
      end;

      accText := FBuffers[i] + BytesBufToString(buf, Int32(bytesRead));

      repeat
        nlPos := Pos(#10, accText);
        if nlPos >= 0 then
        begin
          lineStr := Copy(accText, 0, nlPos);
          Delete(accText, 0, nlPos + 1);
          if (Length(lineStr) > 0) and (lineStr[Length(lineStr) - 1] = 13) then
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
      until nlPos < 0;

      FBuffers[i] := accText;
    end;
  end;

  // Check new incoming connections
  if (pfds[0].revents and POLLIN) <> 0 then
  begin
    clientFd := c_accept(FSocket, nil, nil);
    if clientFd >= 0 then
    begin
      flags := c_fcntl(clientFd, F_GETFL, 0);
      if flags >= 0 then
        c_fcntl(clientFd, F_SETFL, flags or O_NONBLOCK);
      FClients.Add(clientFd);
      FBuffers.Add('');
      if FLastCompleteMsg <> '' then
        SendTo(clientFd, FLastCompleteMsg);
    end;
  end;
end;

procedure TFileOpsIpcServer.SendTo(AClientFd: cint; const ALine: string);
var
  payload: string;
begin
  if AClientFd < 0 then Exit;
  payload := ALine + #10;
  c_send(AClientFd, PChar(payload), csize_t(Length(payload)), MSG_NOSIGNAL);
end;

procedure TFileOpsIpcServer.Broadcast(const ALine: string);
var
  i: Int32;
  clientFd: cint;
begin
  if Pos('"complete"', ALine) >= 0 then
    FLastCompleteMsg := ALine;

  for i := FClients.Count - 1 downto 0 do
  begin
    clientFd := FClients[i];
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
  addr: TSockAddrUn;
  addrLen: cuint32;
begin
  Result := False;
  if FConnected then Exit(True);

  c_signal(SIGPIPE, SIG_IGN);

  FSocket := c_socket(AF_UNIX, SOCK_STREAM, 0);
  if FSocket < 0 then Exit(False);

  FillAbstractSockAddr(FSockName, addr, addrLen);

  if c_connect(FSocket, @addr, addrLen) = 0 then
  begin
    FConnected := True;
    Result := True;
  end
  else
  begin
    c_close(FSocket);
    FSocket := -1;
  end;
end;

procedure TFileOpsIpcClient.Disconnect();
begin
  if FSocket >= 0 then
  begin
    c_close(FSocket);
    FSocket := -1;
  end;
  FConnected := False;
  FRcvBuffer := '';
end;

function SafeReadSelfExe(): string;
begin
  try
    Result := ReadSymlink('/proc/self/exe');
  except
    Result := '';
  end;
end;

function TFileOpsIpcClient.EnsureServerRunning(const AAppPath: string = ''): Boolean;
var
  binPath, selfExe, selfDir: string;
  pid: cint;
  argv: array[0..2] of PChar;
  arg0, arg1: string;
  i: Int32;
  devNull, fd: cint;
begin
  if Connect() then Exit(True);

  if AAppPath <> '' then
    binPath := AAppPath
  else
  begin
    selfExe := SafeReadSelfExe();
    binPath := selfExe;
    if (binPath = '') or not FileExists(binPath) or (ExtractFileName(binPath) <> 'filesama') then
      binPath := ParamStr(0);
    if (binPath <> '') and (not FileExists(binPath) or (ExtractFileName(binPath) <> 'filesama')) then
      binPath := ExpandFileName(binPath);
    if (ExtractFileName(binPath) <> 'filesama') or not FileExists(binPath) then
    begin
      selfDir := ExtractFilePath(selfExe);
      if (selfDir <> '') and FileExists(selfDir + 'target/filesama') then
        binPath := selfDir + 'target/filesama'
      else if (selfDir <> '') and FileExists(selfDir + 'filesama') then
        binPath := selfDir + 'filesama'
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

  pid := c_fork();
  if pid = 0 then
  begin
    c_setsid();
    // In child process: redirect output to log file for diagnosis
    devNull := c_open(PChar('/tmp/filesama-ops.log'), O_WRONLY or O_CREAT or O_APPEND, 438);
    if devNull >= 0 then
    begin
      c_dup2(devNull, 0);
      c_dup2(devNull, 1);
      c_dup2(devNull, 2);
      if devNull > 2 then c_close(devNull);
    end;
    for fd := 3 to 255 do
      c_close(fd);
    c_execv(PChar(binPath), @argv[0]);
    c_exit(127);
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
var
  payload: string;
begin
  Result := False;
  if not FConnected or (FSocket < 0) then Exit(False);
  payload := ALine + #10;
  Result := c_send(FSocket, PChar(payload), csize_t(Length(payload)), MSG_NOSIGNAL) = cssize_t(Length(payload));
  if not Result then
    Disconnect();
end;

function TFileOpsIpcClient.ReadMessage(out AMsg: TFileOpsIpcMessage): Boolean;
var
  pfd: TPollFd;
  buf: array[0..2047] of Byte;
  bytesRead: cssize_t;
  nlPos: Int32;
  lineStr: string;
begin
  AMsg := nil;
  Result := False;
  if not FConnected or (FSocket < 0) then Exit(False);

  pfd.fd := FSocket;
  pfd.events := POLLIN;
  pfd.revents := 0;

  if c_poll(@pfd, 1, 0) > 0 then
  begin
    bytesRead := c_recv(FSocket, @buf[0], SizeOf(buf), 0);
    if bytesRead > 0 then
      FRcvBuffer := FRcvBuffer + BytesBufToString(buf, Int32(bytesRead))
    else if bytesRead = 0 then
    begin
      Disconnect();
      Exit(False);
    end;
  end;

  nlPos := Pos(#10, FRcvBuffer);
  if nlPos >= 0 then
  begin
    lineStr := Copy(FRcvBuffer, 0, nlPos);
    Delete(FRcvBuffer, 0, nlPos + 1);
    if (Length(lineStr) > 0) and (lineStr[Length(lineStr) - 1] = 13) then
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
  i: Int32;
begin
  Result := '';
  if not EnsureServerRunning() then Exit('');

  msg := TFileOpsIpcMessage.Create();
  try
    msg.Cmd := 'enqueue';
    msg.Id := 'job-' + IntToStr(Int64(GetTickCount64())) + '-' + IntToStr(Random(100000));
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
