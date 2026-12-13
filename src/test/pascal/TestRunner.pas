// TestRunner.pas — console test runner for filesama
// Copyright (c) 2026 Dio Affriza — SPDX-License-Identifier: MPL-2.0

program TestRunner;

uses
  Classes, SysUtils, blaise.testing, blaise.testing.runner.text,
  FileSama.Model.Test,
  FileSama.Ops.Test,
  FileSama.Ops.Ipc.Test,
  FileSama.Ops.Engine.Test,
  FileSama.Properties.Test,
  FileSama.Window.Test,
  FileSama.Watch.Test,
  FileSama.Thumbnail.Xdg.Test,
  FileSama.Thumbnail.Generator.Test,
  FileSama.Thumbnail.Service.Test;

begin
  Halt(RunAll());
end.
