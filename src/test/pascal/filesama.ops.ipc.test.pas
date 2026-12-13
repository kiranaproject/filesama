// filesama.ops.ipc.test.pas — unit tests for operations IPC protocol and transport
// Copyright (c) 2026 Dio Affriza — SPDX-License-Identifier: MPL-2.0

unit FileSama.Ops.Ipc.Test;

interface

uses
  Classes, SysUtils, blaise.testing, Floria.DynLib, Floria.Toolkit.Types,
  FileSama.Ops.Ipc;

type
  TFileOpsIpcTest = class(TTestCase)
  private
    FServerReceivedMsg: TFileOpsIpcMessage;
    procedure HandleServerMessage(Sender: TObject; AClientFd: cint; AMsg: TFileOpsIpcMessage);
  protected
    procedure SetUp(); override;
    procedure TearDown(); override;
  published
    procedure TestMessageJsonSerialization();
    procedure TestServerStartAndStop();
    procedure TestClientServerCommunication();
    procedure TestBroadcastToMultipleClients();
    procedure TestEnsureServerRunning();
  end;

implementation

procedure TFileOpsIpcTest.SetUp();
begin
  inherited SetUp();
  FServerReceivedMsg := nil;
end;

procedure TFileOpsIpcTest.TearDown();
begin
  if FServerReceivedMsg <> nil then
  begin
    FServerReceivedMsg.Free();
    FServerReceivedMsg := nil;
  end;
  inherited TearDown();
end;

procedure TFileOpsIpcTest.HandleServerMessage(Sender: TObject; AClientFd: cint; AMsg: TFileOpsIpcMessage);
begin
  if FServerReceivedMsg <> nil then
    FServerReceivedMsg.Free();
  FServerReceivedMsg := TFileOpsIpcMessage.FromJSON(AMsg.ToJSON());
end;

procedure TFileOpsIpcTest.TestMessageJsonSerialization();
var
  msg, parsed: TFileOpsIpcMessage;
  jsonStr: string;
begin
  msg := TFileOpsIpcMessage.Create();
  try
    msg.Cmd := 'enqueue';
    msg.Id := 'job-test-123';
    msg.OpType := 'copy';
    msg.Sources.Add('/tmp/filesama_test/file1.txt');
    msg.Sources.Add('/tmp/filesama_test/file2.txt');
    msg.Destination := '/tmp/filesama_test/dst';
    msg.Collision := 'replace';
    msg.BytesCopied := 1048576;
    msg.TotalBytes := 5242880;
    msg.Speed := 10485760.0;
    msg.Eta := 4;
    msg.CurrentFile := 'file1.txt';
    msg.Status := 'running';

    jsonStr := msg.ToJSON();
    AssertTrue('JSON should not be empty', jsonStr <> '');

    parsed := TFileOpsIpcMessage.FromJSON(jsonStr);
    try
      AssertEquals('Cmd should match', 'enqueue', parsed.Cmd);
      AssertEquals('Id should match', 'job-test-123', parsed.Id);
      AssertEquals('OpType should match', 'copy', parsed.OpType);
      AssertEquals('Sources count should match', 2, parsed.Sources.Count);
      AssertEquals('Source 0 should match', '/tmp/filesama_test/file1.txt', parsed.Sources[0]);
      AssertEquals('Source 1 should match', '/tmp/filesama_test/file2.txt', parsed.Sources[1]);
      AssertEquals('Destination should match', '/tmp/filesama_test/dst', parsed.Destination);
      AssertEquals('Collision should match', 'replace', parsed.Collision);
      AssertEquals('BytesCopied should match', Int64(1048576), parsed.BytesCopied);
      AssertEquals('TotalBytes should match', Int64(5242880), parsed.TotalBytes);
      AssertEquals('Speed should match', 10485760.0, parsed.Speed, 100.0);
      AssertEquals('Eta should match', 4, parsed.Eta);
      AssertEquals('CurrentFile should match', 'file1.txt', parsed.CurrentFile);
      AssertEquals('Status should match', 'running', parsed.Status);
    finally
      parsed.Free();
    end;
  finally
    msg.Free();
  end;
end;

procedure TFileOpsIpcTest.TestServerStartAndStop();
var
  sockName: string;
  server: TFileOpsIpcServer;
begin
  sockName := 'test-filesama-ops-srv-' + IntToStr(GetProcessID()) + '-' + IntToStr(GetTickCount64());
  server := TFileOpsIpcServer.Create(sockName);
  try
    AssertFalse('Server should not be bound initially', server.Bound);
    AssertTrue('Server should start successfully', server.Start());
    AssertTrue('Server should be bound after start', server.Bound);
    server.Stop();
    AssertFalse('Server should not be bound after stop', server.Bound);
  finally
    server.Free();
  end;
end;

procedure TFileOpsIpcTest.TestClientServerCommunication();
var
  sockName: string;
  server: TFileOpsIpcServer;
  client: TFileOpsIpcClient;
  replyMsg: TFileOpsIpcMessage;
  i: Int32;
begin
  sockName := 'test-filesama-ops-comm-' + IntToStr(GetProcessID()) + '-' + IntToStr(GetTickCount64());
  server := TFileOpsIpcServer.Create(sockName);
  client := TFileOpsIpcClient.Create(sockName);
  try
    AssertTrue('Server start should succeed', server.Start());
    AssertTrue('Client connect should succeed', client.Connect());

    server.OnMessage := @HandleServerMessage;
    // Client sends enqueue command
    client.SendLine('{"cmd":"enqueue","id":"job-test-comm","op_type":"copy","destination":"/tmp/test"}');

    // Poll server up to 20 times (200ms)
    for i := 1 to 20 do
    begin
      server.Poll();
      if FServerReceivedMsg <> nil then Break;
      Sleep(10);
    end;

    AssertNotNull('Server should receive message', FServerReceivedMsg);
    AssertEquals('Received cmd should match', 'enqueue', FServerReceivedMsg.Cmd);
    AssertEquals('Received id should match', 'job-test-comm', FServerReceivedMsg.Id);

    // Server broadcasts reply event to client
    server.Broadcast('{"event":"complete","id":"job-test-comm","success":true}');

    replyMsg := nil;
    for i := 1 to 20 do
    begin
      if client.ReadMessage(replyMsg) then Break;
      Sleep(10);
    end;

    AssertNotNull('Client should receive reply message', replyMsg);
    try
      AssertEquals('Reply event should match', 'complete', replyMsg.Evt);
      AssertEquals('Reply id should match', 'job-test-comm', replyMsg.Id);
      AssertTrue('Reply success should be true', replyMsg.Success);
    finally
      replyMsg.Free();
    end;
  finally
    client.Free();
    server.Free();
  end;
end;

procedure TFileOpsIpcTest.TestBroadcastToMultipleClients();
var
  sockName: string;
  server: TFileOpsIpcServer;
  c1, c2: TFileOpsIpcClient;
  m1, m2: TFileOpsIpcMessage;
  i: Int32;
begin
  sockName := 'test-filesama-ops-multi-' + IntToStr(GetProcessID()) + '-' + IntToStr(GetTickCount64());
  server := TFileOpsIpcServer.Create(sockName);
  c1 := TFileOpsIpcClient.Create(sockName);
  c2 := TFileOpsIpcClient.Create(sockName);
  try
    AssertTrue('Server start', server.Start());
    AssertTrue('Client 1 connect', c1.Connect());
    AssertTrue('Client 2 connect', c2.Connect());

    // Allow accept on server
    for i := 1 to 10 do
    begin
      server.Poll();
      Sleep(10);
    end;

    server.Broadcast('{"event":"progress","id":"job-broadcast","bytes":100}');

    m1 := nil;
    m2 := nil;
    for i := 1 to 20 do
    begin
      if m1 = nil then c1.ReadMessage(m1);
      if m2 = nil then c2.ReadMessage(m2);
      if (m1 <> nil) and (m2 <> nil) then Break;
      Sleep(10);
    end;

    AssertNotNull('Client 1 should receive broadcast', m1);
    AssertNotNull('Client 2 should receive broadcast', m2);
    try
      AssertEquals('m1 id', 'job-broadcast', m1.Id);
      AssertEquals('m2 id', 'job-broadcast', m2.Id);
    finally
      if m1 <> nil then m1.Free();
      if m2 <> nil then m2.Free();
    end;
  finally
    c1.Free();
    c2.Free();
    server.Free();
  end;
end;

procedure TFileOpsIpcTest.TestEnsureServerRunning();
var
  client: TFileOpsIpcClient;
  jobId: string;
begin
  client := TFileOpsIpcClient.Create();
  try
    AssertTrue('EnsureServerRunning should start or connect to server', client.EnsureServerRunning());
    AssertTrue('Client should be connected', client.Connected);

    jobId := client.EnqueueOperation('copy', ['/tmp'], '/tmp', 'prompt');
    AssertTrue('Enqueued jobId should not be empty', jobId <> '');
  finally
    client.Free();
  end;
end;

initialization
  RegisterTest(TFileOpsIpcTest);

end.
