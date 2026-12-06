// filesama.styles.pas — theme and dark mode CSS styling for FileSama
// Copyright (c) 2026 Dio Affriza — SPDX-License-Identifier: MPL-2.0

unit FileSama.Styles;

{$mode objfpc}{$H+}

interface

procedure ApplyFileSamaStyles();

implementation

uses
  Floria.Toolkit;

const
  FILESAMA_CSS =
    // ── Main window places sidebar ──
    'container#sidebar, #sidebar {' + LineEnding +
    '    background-color: var(--plate-bg, #f6f8fa);' + LineEnding +
    '    border: none;' + LineEnding +
    '    box-shadow: none;' + LineEnding +
    '}' + LineEnding +
    'window.dark container#sidebar, window.dark #sidebar, container#sidebar.dark, #sidebar.dark {' + LineEnding +
    '    background-color: var(--plate-bg, #1e1e24);' + LineEnding +
    '    border: none;' + LineEnding +
    '    box-shadow: none;' + LineEnding +
    '}' + LineEnding +

    // ── Dialog root & shared labels ──
    'container.dialog-root, .dialog-root {' + LineEnding +
    '    background-color: var(--window-bg, #fafbfc);' + LineEnding +
    '}' + LineEnding +
    'window.dark container.dialog-root, window.dark .dialog-root, container.dialog-root.dark, .dialog-root.dark {' + LineEnding +
    '    background-color: var(--window-bg, #18181b);' + LineEnding +
    '}' + LineEnding +
    'label.section-title, .section-title {' + LineEnding +
    '    font-weight: bold;' + LineEnding +
    '    font-size: 12px;' + LineEnding +
    '    color: var(--text-dark, #24292e);' + LineEnding +
    '}' + LineEnding +
    'window.dark label.section-title, window.dark .section-title, label.section-title.dark, .section-title.dark {' + LineEnding +
    '    font-weight: bold;' + LineEnding +
    '    font-size: 12px;' + LineEnding +
    '    color: var(--text-dark, #f1f5f9);' + LineEnding +
    '}' + LineEnding +
    'label.muted-label, .muted-label {' + LineEnding +
    '    color: var(--text-disabled, #586069);' + LineEnding +
    '}' + LineEnding +
    'window.dark label.muted-label, window.dark .muted-label, label.muted-label.dark, .muted-label.dark {' + LineEnding +
    '    color: var(--text-disabled, #94a3b8);' + LineEnding +
    '}' + LineEnding +
    'container.props-divider, .props-divider {' + LineEnding +
    '    background-color: var(--border-color, #e1e4e8);' + LineEnding +
    '}' + LineEnding +
    'window.dark container.props-divider, window.dark .props-divider, container.props-divider.dark, .props-divider.dark {' + LineEnding +
    '    background-color: var(--border-color, #3f3f46);' + LineEnding +
    '}' + LineEnding +
    'label.status-success, .status-success {' + LineEnding +
    '    color: #28a745;' + LineEnding +
    '}' + LineEnding +
    'window.dark label.status-success, window.dark .status-success, label.status-success.dark, .status-success.dark {' + LineEnding +
    '    color: #4ade80;' + LineEnding +
    '}' + LineEnding +

    // ── Properties bottom bar & Operations footer ──
    'container.props-bottom-bar, .props-bottom-bar, container.ops-footer, .ops-footer {' + LineEnding +
    '    background-color: var(--plate-bg, #f1f3f5);' + LineEnding +
    '    border-top: 1px solid var(--border-color, #e1e4e8);' + LineEnding +
    '}' + LineEnding +
    'window.dark container.props-bottom-bar, window.dark .props-bottom-bar, container.props-bottom-bar.dark, .props-bottom-bar.dark,' + LineEnding +
    'window.dark container.ops-footer, window.dark .ops-footer, container.ops-footer.dark, .ops-footer.dark {' + LineEnding +
    '    background-color: var(--plate-bg, #202026);' + LineEnding +
    '    border-top: 1px solid var(--border-color, #3f3f46);' + LineEnding +
    '}' + LineEnding +

    // ── File Operations header & cards ──
    'container.ops-header, .ops-header {' + LineEnding +
    '    background-color: var(--surface-bg, #ffffff);' + LineEnding +
    '    border-bottom: 1px solid var(--border-color, #e2e8f0);' + LineEnding +
    '}' + LineEnding +
    'window.dark container.ops-header, window.dark .ops-header, container.ops-header.dark, .ops-header.dark {' + LineEnding +
    '    background-color: var(--plate-bg, #202026);' + LineEnding +
    '    border-bottom: 1px solid var(--border-color, #3f3f46);' + LineEnding +
    '}' + LineEnding +
    'label.ops-header-title, .ops-header-title {' + LineEnding +
    '    font-weight: bold;' + LineEnding +
    '    font-size: 14px;' + LineEnding +
    '    color: var(--text-dark, #1e293b);' + LineEnding +
    '}' + LineEnding +
    'window.dark label.ops-header-title, window.dark .ops-header-title, label.ops-header-title.dark, .ops-header-title.dark {' + LineEnding +
    '    font-weight: bold;' + LineEnding +
    '    font-size: 14px;' + LineEnding +
    '    color: var(--text-dark, #f1f5f9);' + LineEnding +
    '}' + LineEnding +
    'container.ops-card, .ops-card {' + LineEnding +
    '    background-color: var(--surface-bg, #ffffff);' + LineEnding +
    '    border: 1px solid var(--border-color, #e2e8f0);' + LineEnding +
    '    border-radius: 8px;' + LineEnding +
    '    box-shadow: 0 1px 3px rgba(0,0,0,0.05);' + LineEnding +
    '}' + LineEnding +
    'window.dark container.ops-card, window.dark .ops-card, container.ops-card.dark, .ops-card.dark {' + LineEnding +
    '    background-color: var(--surface-bg, #24242c);' + LineEnding +
    '    border: 1px solid var(--border-color, #3f3f46);' + LineEnding +
    '    border-radius: 8px;' + LineEnding +
    '    box-shadow: none;' + LineEnding +
    '}' + LineEnding +
    'label.ops-card-title, .ops-card-title {' + LineEnding +
    '    font-weight: 600;' + LineEnding +
    '    font-size: 13px;' + LineEnding +
    '    color: var(--text-dark, #0f172a);' + LineEnding +
    '}' + LineEnding +
    'window.dark label.ops-card-title, window.dark .ops-card-title, label.ops-card-title.dark, .ops-card-title.dark {' + LineEnding +
    '    font-weight: 600;' + LineEnding +
    '    font-size: 13px;' + LineEnding +
    '    color: var(--text-dark, #f8fafc);' + LineEnding +
    '}' + LineEnding +
    'label.ops-card-percent, .ops-card-percent {' + LineEnding +
    '    font-weight: bold;' + LineEnding +
    '    font-size: 13px;' + LineEnding +
    '    text-alignment: right;' + LineEnding +
    '    color: var(--accent-color, #2563eb);' + LineEnding +
    '}' + LineEnding +
    'window.dark label.ops-card-percent, window.dark .ops-card-percent, label.ops-card-percent.dark, .ops-card-percent.dark {' + LineEnding +
    '    font-weight: bold;' + LineEnding +
    '    font-size: 13px;' + LineEnding +
    '    text-alignment: right;' + LineEnding +
    '    color: var(--accent-hover, #60a5fa);' + LineEnding +
    '}' + LineEnding +
    'label.ops-card-sub, .ops-card-sub {' + LineEnding +
    '    font-size: 11px;' + LineEnding +
    '    color: var(--text-disabled, #64748b);' + LineEnding +
    '}' + LineEnding +
    'window.dark label.ops-card-sub, window.dark .ops-card-sub, label.ops-card-sub.dark, .ops-card-sub.dark {' + LineEnding +
    '    font-size: 11px;' + LineEnding +
    '    color: var(--text-disabled, #94a3b8);' + LineEnding +
    '}' + LineEnding +
    'label.ops-metric, .ops-metric {' + LineEnding +
    '    font-size: 11px;' + LineEnding +
    '    color: var(--text-color, #475569);' + LineEnding +
    '}' + LineEnding +
    'window.dark label.ops-metric, window.dark .ops-metric, label.ops-metric.dark, .ops-metric.dark {' + LineEnding +
    '    font-size: 11px;' + LineEnding +
    '    color: var(--text-color, #cbd5e1);' + LineEnding +
    '}' + LineEnding +
    'label.ops-metric-right, .ops-metric-right {' + LineEnding +
    '    font-size: 11px;' + LineEnding +
    '    color: var(--text-color, #475569);' + LineEnding +
    '    text-alignment: right;' + LineEnding +
    '}' + LineEnding +
    'window.dark label.ops-metric-right, window.dark .ops-metric-right, label.ops-metric-right.dark, .ops-metric-right.dark {' + LineEnding +
    '    font-size: 11px;' + LineEnding +
    '    color: var(--text-color, #cbd5e1);' + LineEnding +
    '    text-alignment: right;' + LineEnding +
    '}' + LineEnding +
    'label.ops-footer-text, .ops-footer-text {' + LineEnding +
    '    font-size: 12px;' + LineEnding +
    '    color: var(--text-disabled, #64748b);' + LineEnding +
    '}' + LineEnding +
    'window.dark label.ops-footer-text, window.dark .ops-footer-text, label.ops-footer-text.dark, .ops-footer-text.dark {' + LineEnding +
    '    font-size: 12px;' + LineEnding +
    '    color: var(--text-disabled, #94a3b8);' + LineEnding +
    '}' + LineEnding +

    // ── File Operations buttons & conflict alert ──
    'button.ops-btn, .ops-btn {' + LineEnding +
    '    border-radius: 6px;' + LineEnding +
    '    border: 1px solid var(--btn-border, #cbd5e1);' + LineEnding +
    '    background-color: var(--plate-bg, #ffffff);' + LineEnding +
    '    color: var(--btn-color, #334155);' + LineEnding +
    '    font-size: 11px;' + LineEnding +
    '    font-weight: 500;' + LineEnding +
    '}' + LineEnding +
    'window.dark button.ops-btn, window.dark .ops-btn, button.ops-btn.dark, .ops-btn.dark {' + LineEnding +
    '    border-radius: 6px;' + LineEnding +
    '    border: 1px solid var(--btn-border, #3f3f46);' + LineEnding +
    '    background-color: var(--plate-bg, #2a2d36);' + LineEnding +
    '    color: var(--btn-color, #e2e8f0);' + LineEnding +
    '    font-size: 11px;' + LineEnding +
    '    font-weight: 500;' + LineEnding +
    '}' + LineEnding +
    'button.ops-btn-primary, .ops-btn-primary {' + LineEnding +
    '    border-radius: 6px;' + LineEnding +
    '    border: 1px solid var(--accent-color, #2563eb);' + LineEnding +
    '    background-color: var(--accent-color, #2563eb);' + LineEnding +
    '    color: #ffffff;' + LineEnding +
    '    font-size: 11px;' + LineEnding +
    '    font-weight: 600;' + LineEnding +
    '}' + LineEnding +
    'button.ops-btn-danger, .ops-btn-danger {' + LineEnding +
    '    border-radius: 6px;' + LineEnding +
    '    border: 1px solid #fca5a5;' + LineEnding +
    '    background-color: #fef2f2;' + LineEnding +
    '    color: #b91c1c;' + LineEnding +
    '    font-size: 11px;' + LineEnding +
    '    font-weight: 500;' + LineEnding +
    '}' + LineEnding +
    'window.dark button.ops-btn-danger, window.dark .ops-btn-danger, button.ops-btn-danger.dark, .ops-btn-danger.dark {' + LineEnding +
    '    border-radius: 6px;' + LineEnding +
    '    border: 1px solid rgba(239, 68, 68, 0.45);' + LineEnding +
    '    background-color: rgba(239, 68, 68, 0.16);' + LineEnding +
    '    color: #fca5a5;' + LineEnding +
    '    font-size: 11px;' + LineEnding +
    '    font-weight: 500;' + LineEnding +
    '}' + LineEnding +
    'container.ops-conflict-card, .ops-conflict-card {' + LineEnding +
    '    background-color: #fffbeb;' + LineEnding +
    '    border: 1px solid #fde68a;' + LineEnding +
    '    border-radius: 8px;' + LineEnding +
    '    box-shadow: 0 1px 3px rgba(0,0,0,0.05);' + LineEnding +
    '}' + LineEnding +
    'window.dark container.ops-conflict-card, window.dark .ops-conflict-card, container.ops-conflict-card.dark, .ops-conflict-card.dark {' + LineEnding +
    '    background-color: rgba(234, 179, 8, 0.12);' + LineEnding +
    '    border: 1px solid rgba(234, 179, 8, 0.35);' + LineEnding +
    '    border-radius: 8px;' + LineEnding +
    '    box-shadow: none;' + LineEnding +
    '}' + LineEnding +
    'label.ops-conflict-title, .ops-conflict-title {' + LineEnding +
    '    font-weight: 600;' + LineEnding +
    '    font-size: 13px;' + LineEnding +
    '    color: #92400e;' + LineEnding +
    '}' + LineEnding +
    'window.dark label.ops-conflict-title, window.dark .ops-conflict-title, label.ops-conflict-title.dark, .ops-conflict-title.dark {' + LineEnding +
    '    font-weight: 600;' + LineEnding +
    '    font-size: 13px;' + LineEnding +
    '    color: #fcd34d;' + LineEnding +
    '}' + LineEnding +
    'label.ops-conflict-detail, .ops-conflict-detail {' + LineEnding +
    '    font-size: 11px;' + LineEnding +
    '    color: #b45309;' + LineEnding +
    '}' + LineEnding +
    'window.dark label.ops-conflict-detail, window.dark .ops-conflict-detail, label.ops-conflict-detail.dark, .ops-conflict-detail.dark {' + LineEnding +
    '    font-size: 11px;' + LineEnding +
    '    color: #fde68a;' + LineEnding +
    '}' + LineEnding +
    'container.trash-banner, .trash-banner {' + LineEnding +
    '    background-color: #f8fafc;' + LineEnding +
    '    border: 1px solid #cbd5e1;' + LineEnding +
    '    border-radius: 8px;' + LineEnding +
    '}' + LineEnding +
    'window.dark container.trash-banner, window.dark .trash-banner, container.trash-banner.dark, .trash-banner.dark {' + LineEnding +
    '    background-color: #1f2430;' + LineEnding +
    '    border: 1px solid #334155;' + LineEnding +
    '    border-radius: 8px;' + LineEnding +
    '}' + LineEnding +
    'label.trash-banner-text, .trash-banner-text {' + LineEnding +
    '    font-size: 12px;' + LineEnding +
    '    font-weight: 500;' + LineEnding +
    '    color: #334155;' + LineEnding +
    '}' + LineEnding +
    'window.dark label.trash-banner-text, window.dark .trash-banner-text, label.trash-banner-text.dark, .trash-banner-text.dark {' + LineEnding +
    '    font-size: 12px;' + LineEnding +
    '    font-weight: 500;' + LineEnding +
    '    color: #e2e8f0;' + LineEnding +
    '}' + LineEnding;

var
  GStylesApplied: Boolean = False;

procedure ApplyFileSamaStyles();
begin
  if GStylesApplied then Exit;
  FtApp().AppendCssString(FILESAMA_CSS);
  GStylesApplied := True;
end;

end.
