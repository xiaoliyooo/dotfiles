#!/usr/bin/env python3
"""判断 kitty 当前聚焦窗口是否处于 AI Agent 对话界面。输出 agent:<name> 或 default:<reason>。"""

import getpass
import glob
import json
import os
import re
import shutil
import socket
import struct
import subprocess
import sys
import tempfile

KITTY_SOCKET_PREFIX = "/tmp/locator_vim_kitty--"
AGENT_NAMES = frozenset({"agy", "opencode", "claude", "codex"})
AGENT_PREFIXES = ("claude-", "codex-", "opencode-")
AGENT_PATH_MAP = {
    "/claude/versions/": "claude",
    "/.local/share/claude/": "claude",
    "/@anthropic-ai/claude-code/": "claude",
    "/@openai/codex/": "codex",
    "/opencode/": "opencode",
}
RUNTIME_WRAPPERS = frozenset({"node", "bun", "deno", "caffeinate"})
NON_AGENT_TUIS = frozenset({"vim", "vi", "less", "more", "man", "fzf", "lazygit", "yazi", "btop", "htop"})
NVIM_EVAL_EXPR = 'json_encode({"mode": mode(), "buftype": &buftype, "job_pid": get(b:, "terminal_job_pid", 0)})'


def run_cmd(args, timeout=0.5):
    try:
        res = subprocess.run(args, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True, timeout=timeout)
        return res.stdout if res.returncode == 0 else None
    except (OSError, subprocess.TimeoutExpired):
        return None


def normalize_tty(tty):
    tty = (tty or "").strip().removeprefix("/dev/")
    if tty in ("", "?", "??"):
        return ""
    return re.sub(r"^s(\d+)$", r"ttys\1", tty)


def clean_name(token):
    base = os.path.basename((token or "").strip()).lower().lstrip("-")
    for ext in (".exe", ".js", ".mjs", ".cjs"):
        base = base.removesuffix(ext)
    return base


def match_agent_token(token):
    if not token:
        return None
    low = token.lower()
    for marker, agent in AGENT_PATH_MAP.items():
        if marker in low:
            return agent
    base = clean_name(token)
    if base in AGENT_NAMES:
        return base
    for prefix in AGENT_PREFIXES:
        if base.startswith(prefix):
            return prefix[:-1]
    return None


def match_agent_args(args_str):
    parts = (args_str or "").split()
    if not parts:
        return None
    matched = match_agent_token(parts[0])
    if matched:
        return matched
    if clean_name(parts[0]) in RUNTIME_WRAPPERS:
        for arg in parts[1:6]:
            if arg.startswith("-") or arg.isdigit():
                continue
            return match_agent_token(arg)
    return None


def pick_focused(items):
    for key in ("is_focused", "last_focused", "is_active"):
        for item in items or ():
            if item.get(key):
                return item
    return items[0] if items else None


def focused_kitty_window(kitty_pid, kitten_path):
    sock = f"{KITTY_SOCKET_PREFIX}-{kitty_pid}"
    if not os.path.exists(sock):
        return None
    out = run_cmd([kitten_path, "@", "--to", f"unix:{sock}", "ls"], timeout=0.6)
    if not out:
        return None
    try:
        os_win = pick_focused(json.loads(out))
        tab = pick_focused(os_win and os_win.get("tabs"))
        return pick_focused(tab and tab.get("windows"))
    except json.JSONDecodeError:
        return None


def load_processes():
    out = run_cmd(["/bin/ps", "-axo", "pid=,ppid=,tty=,stat=,args="], timeout=0.6) or ""
    procs, children, fg_by_tty = {}, {}, {}
    for line in out.splitlines():
        parts = line.strip().split(None, 4)
        if len(parts) < 5:
            continue
        try:
            pid, ppid = int(parts[0]), int(parts[1])
        except ValueError:
            continue
        tty, stat, args = normalize_tty(parts[2]), parts[3], parts[4]
        procs[pid] = (tty, args)
        children.setdefault(ppid, []).append(pid)
        if tty and "+" in stat:
            fg_by_tty.setdefault(tty, []).append(pid)
    return procs, children, fg_by_tty


def load_tmux_clients():
    tmux = "/opt/homebrew/bin/tmux" if os.path.isfile("/opt/homebrew/bin/tmux") else shutil.which("tmux")
    if not tmux:
        return {}
    out = run_cmd([tmux, "list-clients", "-F", "#{client_pid}\t#{pane_in_mode}\t#{pane_current_command}\t#{pane_tty}"])
    clients = {}
    for line in (out or "").splitlines():
        fields = line.split("\t")
        if len(fields) >= 4 and fields[0].isdigit():
            clients[int(fields[0])] = (fields[1] == "1", fields[2], normalize_tty(fields[3]))
    return clients


def proc_name(procs, pid):
    info = procs.get(pid)
    return clean_name(info[1].split(None, 1)[0]) if info else ""


def find_nvim_socket(nvim_pid, procs, children):
    cands = [nvim_pid] + [c for c in children.get(nvim_pid, ()) if proc_name(procs, c) == "nvim"]
    tmp_dirs = []
    env_out = run_cmd(["/bin/ps", "eww", "-p", str(nvim_pid), "-o", "command="], timeout=0.4) or ""
    if m := re.search(r"(?:^|\s)TMPDIR=([^\s]+)", env_out):
        tmp_dirs.append(m.group(1).rstrip("/"))
    for d in (os.environ.get("TMPDIR"), tempfile.gettempdir(), "/tmp"):
        if d and (d := d.rstrip("/")) not in tmp_dirs:
            tmp_dirs.append(d)

    user = getpass.getuser()
    for d in tmp_dirs:
        base = os.path.join(d, f"nvim.{user}")
        if not os.path.isdir(base):
            continue
        for pid in reversed(cands):
            if matches := glob.glob(os.path.join(base, "*", f"nvim.{pid}.*")):
                return matches[0]
    return None


def _pack_mp_str(s):
    b = s.encode()
    n = len(b)
    if n < 32:
        return bytes([0xA0 | n]) + b
    if n < 256:
        return b"\xd9" + bytes([n]) + b
    return b"\xda" + struct.pack(">H", n) + b


def _unpack_nvim_eval_reply(buf):
    # 预期响应帧：[1, 1, nil, "<json>"] -> 前 4 字节固定为 94 01 01 c0
    if len(buf) < 5 or buf[:4] != b"\x94\x01\x01\xc0":
        return None
    tag = buf[4]
    if 0xA0 <= tag <= 0xBF:
        start, n = 5, tag & 0x1F
    elif tag == 0xD9 and len(buf) >= 6:
        start, n = 6, buf[5]
    elif tag == 0xDA and len(buf) >= 7:
        start, n = 7, struct.unpack(">H", buf[5:7])[0]
    else:
        return None
    return buf[start : start + n].decode("utf-8", errors="replace") if len(buf) >= start + n else None


def query_nvim_state(sock_path):
    if not sock_path:
        return None
    req = b"\x94\x00\x01" + _pack_mp_str("nvim_eval") + b"\x91" + _pack_mp_str(NVIM_EVAL_EXPR)
    try:
        with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as s:
            s.settimeout(0.4)
            s.connect(sock_path)
            s.sendall(req)
            buf = bytearray()
            while chunk := s.recv(4096):
                buf.extend(chunk)
                if raw := _unpack_nvim_eval_reply(buf):
                    return json.loads(raw)
    except (OSError, json.JSONDecodeError):
        return None
    return None


def classify(pids, procs, children, fg_by_tty, tmux_cache, depth=0):
    if depth > 6 or not pids:
        return "default:empty"

    def get_tmux():
        if "data" not in tmux_cache:
            tmux_cache["data"] = load_tmux_clients()
        return tmux_cache["data"]

    def from_tmux(client):
        in_mode, cur_cmd, pane_tty = client
        if in_mode:
            return "default:tmux-copy-mode"
        if pane_tty and pane_tty in fg_by_tty:
            return classify(fg_by_tty[pane_tty], procs, children, fg_by_tty, tmux_cache, depth + 1)
        if matched := match_agent_token(cur_cmd):
            return f"agent:{matched}"
        return f"default:{clean_name(cur_cmd) or 'tmux'}"

    # 1. 优先识别 Neovim（同步覆盖在 Agent 内打开外部 nvim 编辑的场景）
    for pid in pids:
        if proc_name(procs, pid) == "nvim":
            state = query_nvim_state(find_nvim_socket(pid, procs, children))
            if not state or state.get("buftype") != "terminal":
                return "default:nvim"
            if state.get("mode") != "t":
                return f"default:nvim-mode-{state.get('mode', '')}"
            job_pid = state.get("job_pid") or 0
            if job_pid not in procs:
                return "default:nvim-no-job"
            next_pids = fg_by_tty.get(procs[job_pid][0]) or [job_pid]
            return classify(next_pids, procs, children, fg_by_tty, tmux_cache, depth + 1)

    # 2. 识别 tmux client
    for pid in pids:
        if proc_name(procs, pid) == "tmux":
            clients = get_tmux()
            for cand in [pid] + children.get(pid, []):
                if cand in clients:
                    return from_tmux(clients[cand])

    # 3. 其他非 Agent 交互 TUI
    for pid in pids:
        if (name := proc_name(procs, pid)) in NON_AGENT_TUIS:
            return f"default:{name}"

    # 4. 匹配 Agent CLI
    for pid in pids:
        if pid in procs and (matched := match_agent_args(procs[pid][1])):
            return f"agent:{matched}"

    return f"default:{proc_name(procs, pids[0]) or 'unknown'}"


def detect(kitty_pid, kitten_path):
    win = focused_kitty_window(kitty_pid, kitten_path)
    if not win or win.get("at_prompt"):
        return "default:prompt"
    fg_pids = [p["pid"] for p in (win.get("foreground_processes") or ()) if isinstance(p.get("pid"), int)]
    if not fg_pids:
        return "default:no-fg"
    procs, children, fg_by_tty = load_processes()
    return classify(fg_pids, procs, children, fg_by_tty, {})


if __name__ == "__main__":
    if len(sys.argv) < 2:
        print("default:missing-pid")
    else:
        kitten = sys.argv[2] if len(sys.argv) > 2 else "/Applications/kitty.app/Contents/MacOS/kitten"
        print(detect(sys.argv[1], kitten))
