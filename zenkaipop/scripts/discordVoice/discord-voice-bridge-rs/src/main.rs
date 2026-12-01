mod json;

use json::Val;
use std::collections::{BTreeMap, HashMap, HashSet};
use std::env;
use std::fs::{self, OpenOptions};
use std::io::{self, BufRead, BufReader, Read, Write};
use std::os::unix::fs::{FileTypeExt, MetadataExt, OpenOptionsExt, PermissionsExt};
use std::os::unix::net::{UnixListener, UnixStream};
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::sync::{Arc, Mutex};
use std::thread;
use std::time::Duration;

const CLIENT_ID: &str = "207646673902501888";
const TOKEN_URL: &str = "https://streamkit.discord.com/overlay/token";
const AUTHORIZATION_TIMEOUT_SECS: u64 = 12;
const COMPANION_WRITE_TIMEOUT_SECS: u64 = 2;
const COMPANION_READ_LIMIT: usize = 512 * 1024;

const OP_HANDSHAKE: u32 = 0;
const OP_FRAME: u32 = 1;
const OP_CLOSE: u32 = 2;
const OP_PING: u32 = 3;
const OP_PONG: u32 = 4;

fn emit(kind: &str, extra: &[(&str, Val)]) {
    let mut obj = Val::obj();
    obj.insert("type", Val::Str(kind.to_string()));
    for (k, v) in extra {
        obj.insert(*k, v.clone());
    }
    let stdout = io::stdout();
    let mut lock = stdout.lock();
    let _ = writeln!(lock, "{}", obj.to_json());
    let _ = lock.flush();
}

struct BridgeState {
    discord_writer: Option<UnixStream>,
    discord_gen: u64,
    current_path: String,
    nonce: u64,
    pending: HashMap<String, String>,
    users: BTreeMap<String, Val>,
    channel: Option<Val>,
    guilds: HashMap<String, (String, String)>,
    mute: bool,
    deaf: bool,
    auth_failed_paths: HashSet<String>,
    token_path: PathBuf,
    vencord_socket_path: Option<PathBuf>,
    vencord_socket_inode: Option<u64>,
    vencord_writer: Option<UnixStream>,
    vencord_gen: u64,
    vencord_active: bool,
    vencord_signature: String,
}

impl BridgeState {
    fn new() -> Self {
        let home = env::var("HOME").unwrap_or_else(|_| "/tmp".to_string());
        let cache = env::var("XDG_CACHE_HOME").unwrap_or_else(|_| format!("{home}/.cache"));
        let token_path = PathBuf::from(cache)
            .join("quickshell-ii")
            .join("discord-voice-token.json");
        let vencord_socket_path = env::var("XDG_RUNTIME_DIR")
            .ok()
            .filter(|s| !s.is_empty())
            .map(|r| PathBuf::from(r).join("ii-discord-voice-vencord.sock"));
        Self {
            discord_writer: None,
            discord_gen: 0,
            current_path: String::new(),
            nonce: 0,
            pending: HashMap::new(),
            users: BTreeMap::new(),
            channel: None,
            guilds: HashMap::new(),
            mute: false,
            deaf: false,
            auth_failed_paths: HashSet::new(),
            token_path,
            vencord_socket_path,
            vencord_socket_inode: None,
            vencord_writer: None,
            vencord_gen: 0,
            vencord_active: false,
            vencord_signature: String::new(),
        }
    }

    fn next_nonce(&mut self) -> String {
        self.nonce += 1;
        self.nonce.to_string()
    }

    fn read_token(&self) -> String {
        let _ = fs::set_permissions(&self.token_path, fs::Permissions::from_mode(0o600));
        fs::read_to_string(&self.token_path)
            .ok()
            .and_then(|s| json::parse(&s).ok())
            .map(|v| v.get_str("access_token").to_string())
            .unwrap_or_default()
    }

    fn save_token(&self, tok: &str) {
        if let Some(parent) = self.token_path.parent() {
            let _ = fs::create_dir_all(parent);
        }
        let mut obj = Val::obj();
        obj.insert("access_token", Val::Str(tok.to_string()));
        if let Ok(mut f) = OpenOptions::new()
            .write(true)
            .create(true)
            .truncate(true)
            .mode(0o600)
            .open(&self.token_path)
        {
            let _ = f.write_all(obj.to_json().as_bytes());
        }
    }

    fn clear_token(&self) {
        let _ = fs::remove_file(&self.token_path);
    }

    fn send_frame(&mut self, payload: &Val, opcode: u32) -> io::Result<()> {
        let Some(ref mut w) = self.discord_writer else {
            return Ok(());
        };
        let body = payload.to_json();
        let bytes = body.as_bytes();
        let mut hdr = [0u8; 8];
        hdr[..4].copy_from_slice(&opcode.to_le_bytes());
        hdr[4..8].copy_from_slice(&(bytes.len() as u32).to_le_bytes());
        w.write_all(&hdr)?;
        w.write_all(bytes)?;
        w.flush()
    }

    fn command(&mut self, name: &str, args: Option<Val>) {
        let nonce = self.next_nonce();
        self.pending.insert(nonce.clone(), name.to_string());
        let mut payload = Val::obj();
        payload.insert("cmd", Val::Str(name.to_string()));
        payload.insert("nonce", Val::Str(nonce));
        if let Some(a) = args {
            payload.insert("args", a);
        }
        let _ = self.send_frame(&payload, OP_FRAME);
    }

    fn subscribe(&mut self, event: &str, channel_id: &str) {
        let nonce = self.next_nonce();
        self.pending.insert(nonce.clone(), format!("SUB_{event}"));
        let mut payload = Val::obj();
        payload.insert("cmd", Val::Str("SUBSCRIBE".to_string()));
        payload.insert("evt", Val::Str(event.to_string()));
        payload.insert("nonce", Val::Str(nonce));
        if !channel_id.is_empty() {
            let mut a = Val::obj();
            a.insert("channel_id", Val::Str(channel_id.to_string()));
            payload.insert("args", a);
        }
        let _ = self.send_frame(&payload, OP_FRAME);
    }

    fn close_discord(&mut self) {
        if let Some(w) = self.discord_writer.take() {
            let _ = w.shutdown(std::net::Shutdown::Both);
        }
        self.current_path.clear();
    }

    fn authenticate(&mut self, tok: &str) {
        let nonce = self.next_nonce();
        self.pending.insert(nonce.clone(), "AUTHENTICATE".to_string());
        let mut args = Val::obj();
        args.insert("access_token", Val::Str(tok.to_string()));
        let mut payload = Val::obj();
        payload.insert("cmd", Val::Str("AUTHENTICATE".to_string()));
        payload.insert("args", args);
        payload.insert("nonce", Val::Str(nonce));
        let _ = self.send_frame(&payload, OP_FRAME);
    }

    fn users_vec(&self) -> Val {
        Val::Arr(self.users.values().cloned().collect())
    }
}

fn candidate_paths() -> Vec<String> {
    let runtime = env::var("XDG_RUNTIME_DIR").unwrap_or_else(|_| "/tmp".to_string());
    let roots = [
        runtime.clone(),
        format!("{runtime}/app/com.discordapp.Discord"),
        "/tmp".to_string(),
    ];
    let mut out = Vec::with_capacity(30);
    for r in roots {
        for i in 0..10 {
            out.push(format!("{r}/discord-ipc-{i}"));
        }
    }
    out
}

fn receive_frame(r: &mut UnixStream) -> io::Result<(u32, Val)> {
    let mut hdr = [0u8; 8];
    r.read_exact(&mut hdr)?;
    let op = u32::from_le_bytes([hdr[0], hdr[1], hdr[2], hdr[3]]);
    let len = u32::from_le_bytes([hdr[4], hdr[5], hdr[6], hdr[7]]) as usize;
    if len > 4 * 1024 * 1024 {
        return Err(io::Error::new(io::ErrorKind::InvalidData, "frame too large"));
    }
    let mut body = vec![0u8; len];
    r.read_exact(&mut body)?;
    let s = std::str::from_utf8(&body)
        .map_err(|_| io::Error::new(io::ErrorKind::InvalidData, "bad utf8"))?;
    let v = json::parse(s)
        .map_err(|_| io::Error::new(io::ErrorKind::InvalidData, "bad json"))?;
    Ok((op, v))
}

fn voice_user(data: &Val) -> Val {
    let empty = Val::obj();
    let user = data.get("user").unwrap_or(&empty);
    let voice = data.get("voice_state").unwrap_or(&empty);
    let nick = {
        let n = data.get_str("nick");
        if !n.is_empty() {
            n
        } else {
            let gn = user.get_str("global_name");
            if !gn.is_empty() { gn } else { user.get_str("username") }
        }
    };
    let mut o = Val::obj();
    o.insert("id", Val::Str(user.get_str("id").to_string()));
    o.insert("username", Val::Str(user.get_str("username").to_string()));
    o.insert("nick", Val::Str(nick.to_string()));
    o.insert("avatar", Val::Str(user.get_str("avatar").to_string()));
    o.insert("mute", Val::Bool(voice.get_bool("mute") || voice.get_bool("self_mute")));
    o.insert("deaf", Val::Bool(voice.get_bool("deaf") || voice.get_bool("self_deaf")));
    o.insert("speaking", Val::Bool(false));
    o
}

fn exchange_code(code: &str) -> Option<String> {
    let mut req_body = Val::obj();
    req_body.insert("code", Val::Str(code.to_string()));
    let mut child = Command::new("curl")
        .args([
            "-sfS",
            "--max-time", "10",
            "-X", "POST",
            "-H", "Content-Type: application/json",
            "-H", "User-Agent: quickshell-ii/DiscordVoice",
            "--data-binary", "@-",
            TOKEN_URL,
        ])
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .spawn()
        .ok()?;
    if let Some(mut stdin) = child.stdin.take() {
        let _ = stdin.write_all(req_body.to_json().as_bytes());
    }
    let out = child.wait_with_output().ok()?;
    if !out.status.success() {
        return None;
    }
    let text = String::from_utf8(out.stdout).ok()?;
    let parsed = json::parse(&text).ok()?;
    let tok = parsed.get_str("access_token");
    if tok.is_empty() { None } else { Some(tok.to_string()) }
}

fn connect_discord(shared: &Arc<Mutex<BridgeState>>) -> bool {
    {
        let st = shared.lock().unwrap();
        if st.vencord_active && st.vencord_writer.is_some() {
            return true;
        }
        if st.discord_writer.is_some() {
            return true;
        }
    }

    for path in candidate_paths() {
        {
            let st = shared.lock().unwrap();
            if st.auth_failed_paths.contains(&path) {
                continue;
            }
        }
        if !Path::new(&path).exists() {
            continue;
        }
        let Ok(mut stream) = UnixStream::connect(&path) else {
            continue;
        };
        let _ = stream.set_read_timeout(Some(Duration::from_secs(5)));
        let _ = stream.set_write_timeout(Some(Duration::from_secs(5)));

        let mut hs = Val::obj();
        hs.insert("v", Val::Num(1.0));
        hs.insert("client_id", Val::Str(CLIENT_ID.to_string()));
        let body = hs.to_json();
        let bytes = body.as_bytes();
        let mut hdr = [0u8; 8];
        hdr[..4].copy_from_slice(&OP_HANDSHAKE.to_le_bytes());
        hdr[4..8].copy_from_slice(&(bytes.len() as u32).to_le_bytes());
        if stream.write_all(&hdr).is_err() || stream.write_all(bytes).is_err() || stream.flush().is_err() {
            continue;
        }
        let Ok((op, ready)) = receive_frame(&mut stream) else {
            continue;
        };
        if op == OP_CLOSE || ready.get_str("evt") != "READY" {
            continue;
        }
        let _ = stream.set_read_timeout(None);
        let Ok(reader_clone) = stream.try_clone() else {
            continue;
        };

        let gen = {
            let mut st = shared.lock().unwrap();
            st.discord_gen += 1;
            st.discord_writer = Some(stream);
            st.current_path = path.clone();
            let gen = st.discord_gen;
            emit("backend", &[("backend", Val::Str("discord".to_string()))]);
            emit("connected", &[("socket", Val::Str(path.clone()))]);
            let tok = st.read_token();
            if !tok.is_empty() {
                st.authenticate(&tok);
            } else {
                emit("auth_required", &[]);
            }
            gen
        };

        let sh = Arc::clone(shared);
        thread::spawn(move || discord_read_loop(sh, reader_clone, gen));
        return true;
    }

    emit(
        "unavailable",
        &[(
            "message",
            Val::Str("Discord is not running or RPC is unavailable".to_string()),
        )],
    );
    false
}

fn authorize_discord(shared: &Arc<Mutex<BridgeState>>) {
    {
        let st = shared.lock().unwrap();
        if st.vencord_active {
            return;
        }
    }
    if !connect_discord(shared) {
        return;
    }
    let (nonce, path) = {
        let mut st = shared.lock().unwrap();
        emit("authorizing", &[]);
        let nonce = st.next_nonce();
        st.pending.insert(nonce.clone(), "AUTHORIZE".to_string());
        let mut args = Val::obj();
        args.insert("client_id", Val::Str(CLIENT_ID.to_string()));
        args.insert(
            "scopes",
            Val::Arr(vec![
                Val::Str("rpc".to_string()),
                Val::Str("rpc.voice.read".to_string()),
                Val::Str("rpc.voice.write".to_string()),
            ]),
        );
        args.insert("prompt", Val::Str("none".to_string()));
        let mut payload = Val::obj();
        payload.insert("cmd", Val::Str("AUTHORIZE".to_string()));
        payload.insert("args", args);
        payload.insert("nonce", Val::Str(nonce.clone()));
        let _ = st.send_frame(&payload, OP_FRAME);
        (nonce, st.current_path.clone())
    };

    let sh = Arc::clone(shared);
    thread::spawn(move || {
        thread::sleep(Duration::from_secs(AUTHORIZATION_TIMEOUT_SECS));
        let timed_out = {
            let mut st = sh.lock().unwrap();
            if st.pending.get(&nonce).map(|s| s.as_str()) == Some("AUTHORIZE") {
                st.pending.remove(&nonce);
                st.auth_failed_paths.insert(path);
                st.close_discord();
                true
            } else {
                false
            }
        };
        if timed_out {
            if connect_discord(&sh) {
                authorize_discord(&sh);
            } else {
                emit(
                    "error",
                    &[(
                        "message",
                        Val::Str(
                            "The connected Discord client does not support voice authorization. Vesktop/Vencord users must install and enable the II Discord Voice companion."
                                .to_string(),
                        ),
                    )],
                );
            }
        }
    });
}

fn select_channel(st: &mut BridgeState, data: Option<&Val>) {
    st.users.clear();
    let Some(d) = data else {
        st.channel = None;
        emit("voice_channel", &[("channel", Val::Null), ("users", Val::Arr(vec![]))]);
        return;
    };
    let cid = d.get_str("id").to_string();
    let cname = {
        let s = d.get_str("name");
        if s.is_empty() { "Voice channel" } else { s }.to_string()
    };
    let gid = d.get_str("guild_id").to_string();
    let (gname, gicon) = st.guilds.get(&gid).cloned().unwrap_or_default();
    let mut ch = Val::obj();
    ch.insert("id", Val::Str(cid.clone()));
    ch.insert("name", Val::Str(cname));
    ch.insert("guild_id", Val::Str(gid.clone()));
    ch.insert("guild_name", Val::Str(gname));
    ch.insert("guild_icon_url", Val::Str(gicon));
    st.channel = Some(ch.clone());

    if let Some(states) = d.get("voice_states").and_then(Val::as_arr) {
        for s in states {
            let u = voice_user(s);
            let uid = u.get_str("id").to_string();
            if !uid.is_empty() {
                st.users.insert(uid, u);
            }
        }
    }
    emit("voice_channel", &[("channel", ch), ("users", st.users_vec())]);
    for ev in [
        "VOICE_STATE_CREATE",
        "VOICE_STATE_UPDATE",
        "VOICE_STATE_DELETE",
        "SPEAKING_START",
        "SPEAKING_STOP",
    ] {
        st.subscribe(ev, &cid);
    }
    st.command("GET_VOICE_SETTINGS", None);
    if !gid.is_empty() {
        let mut a = Val::obj();
        a.insert("guild_id", Val::Str(gid));
        st.command("GET_GUILD", Some(a));
    }
}

fn handle_discord_payload(shared: &Arc<Mutex<BridgeState>>, payload: Val) {
    let nonce = payload.get_str("nonce").to_string();
    let event = payload.get_str("evt").to_string();
    let empty = Val::obj();
    let data = payload.get("data").unwrap_or(&empty).clone();

    if event == "ERROR" {
        let mut st = shared.lock().unwrap();
        let cmd = st.pending.remove(&nonce).unwrap_or_default();
        if cmd == "GET_GUILD" {
            return;
        }
        if cmd == "AUTHENTICATE" {
            st.clear_token();
            emit("auth_required", &[]);
        } else {
            let msg = {
                let m = data.get_str("message");
                if m.is_empty() { "Discord RPC error" } else { m }
            };
            emit("error", &[("message", Val::Str(msg.to_string()))]);
        }
        return;
    }

    let pending_cmd = {
        let mut st = shared.lock().unwrap();
        st.pending.remove(&nonce)
    };
    if let Some(cmd) = pending_cmd {
        match cmd.as_str() {
            "AUTHORIZE" => {
                let code = data.get_str("code").to_string();
                if code.is_empty() {
                    emit(
                        "error",
                        &[("message", Val::Str("Discord authorization was not completed".to_string()))],
                    );
                    return;
                }
                let sh = Arc::clone(shared);
                thread::spawn(move || match exchange_code(&code) {
                    Some(tok) => {
                        let mut st = sh.lock().unwrap();
                        st.save_token(&tok);
                        st.authenticate(&tok);
                    }
                    None => emit(
                        "error",
                        &[("message", Val::Str("Discord token exchange failed".to_string()))],
                    ),
                });
            }
            "AUTHENTICATE" => {
                let mut st = shared.lock().unwrap();
                let u = data.get("user").cloned().unwrap_or_else(Val::obj);
                emit("authenticated", &[("user", u)]);
                st.subscribe("VOICE_CHANNEL_SELECT", "");
                st.subscribe("VOICE_SETTINGS_UPDATE", "");
                st.command("GET_SELECTED_VOICE_CHANNEL", None);
            }
            "GET_SELECTED_VOICE_CHANNEL" => {
                let mut st = shared.lock().unwrap();
                if !data.get_str("id").is_empty() {
                    select_channel(&mut st, Some(&data));
                } else {
                    select_channel(&mut st, None);
                }
            }
            "GET_GUILD" => {
                let mut st = shared.lock().unwrap();
                let gid = data.get_str("id").to_string();
                if !gid.is_empty() {
                    let gname = data.get_str("name").to_string();
                    let gicon = data.get_str("icon_url").to_string();
                    st.guilds.insert(gid.clone(), (gname.clone(), gicon.clone()));
                    if let Some(ref mut ch) = st.channel {
                        if ch.get_str("guild_id") == gid {
                            ch.insert("guild_name", Val::Str(gname));
                            ch.insert("guild_icon_url", Val::Str(gicon));
                            let ch_cl = ch.clone();
                            emit("voice_channel", &[("channel", ch_cl), ("users", st.users_vec())]);
                        }
                    }
                }
            }
            "GET_VOICE_SETTINGS" | "SET_VOICE_SETTINGS" => {
                let mut st = shared.lock().unwrap();
                st.mute = data.get_bool("mute");
                st.deaf = data.get_bool("deaf");
                emit("voice_settings", &[("mute", Val::Bool(st.mute)), ("deaf", Val::Bool(st.deaf))]);
            }
            _ => {}
        }
        return;
    }

    if payload.get_str("cmd") == "DISPATCH" {
        let mut st = shared.lock().unwrap();
        match event.as_str() {
            "VOICE_CHANNEL_SELECT" => st.command("GET_SELECTED_VOICE_CHANNEL", None),
            "VOICE_STATE_CREATE" | "VOICE_STATE_UPDATE" => {
                let mut u = voice_user(&data);
                let uid = u.get_str("id").to_string();
                if !uid.is_empty() {
                    let prev_sp = st.users.get(&uid).map(|o| o.get_bool("speaking")).unwrap_or(false);
                    u.insert("speaking", Val::Bool(prev_sp));
                    st.users.insert(uid, u);
                }
                emit("voice_state", &[("users", st.users_vec())]);
            }
            "VOICE_STATE_DELETE" => {
                let uid = data.get("user").map(|u| u.get_str("id")).unwrap_or("");
                st.users.remove(uid);
                emit("voice_state", &[("users", st.users_vec())]);
            }
            "SPEAKING_START" | "SPEAKING_STOP" => {
                let uid = data.get_str("user_id").to_string();
                if let Some(u) = st.users.get_mut(&uid) {
                    u.insert("speaking", Val::Bool(event == "SPEAKING_START"));
                }
                emit("voice_state", &[("users", st.users_vec())]);
            }
            "VOICE_SETTINGS_UPDATE" => {
                st.mute = data.get_bool("mute");
                st.deaf = data.get_bool("deaf");
                emit("voice_settings", &[("mute", Val::Bool(st.mute)), ("deaf", Val::Bool(st.deaf))]);
            }
            _ => {}
        }
    }
}

fn discord_read_loop(shared: Arc<Mutex<BridgeState>>, mut reader: UnixStream, gen: u64) {
    loop {
        match receive_frame(&mut reader) {
            Ok((OP_PING, payload)) => {
                let mut st = shared.lock().unwrap();
                if st.discord_gen == gen {
                    let _ = st.send_frame(&payload, OP_PONG);
                }
            }
            Ok((OP_CLOSE, _)) => break,
            Ok((OP_FRAME, payload)) => handle_discord_payload(&shared, payload),
            Ok(_) => {}
            Err(_) => break,
        }
    }
    let mut st = shared.lock().unwrap();
    if st.discord_gen == gen && st.discord_writer.is_some() {
        st.close_discord();
        st.users.clear();
        st.channel = None;
        emit("disconnected", &[]);
    }
}

fn current_uid() -> u32 {
    fs::metadata("/proc/self").map(|m| m.uid()).unwrap_or(0)
}

fn start_vencord_server(shared: Arc<Mutex<BridgeState>>) {
    let sock_path = {
        let st = shared.lock().unwrap();
        match st.vencord_socket_path.clone() {
            Some(p) => p,
            None => return,
        }
    };

    if let Ok(meta) = fs::symlink_metadata(&sock_path) {
        if !meta.file_type().is_socket() || meta.uid() != current_uid() {
            emit(
                "companion_error",
                &[("message", Val::Str("Refusing unsafe Vesktop companion socket path".to_string()))],
            );
            return;
        }
        let _ = fs::remove_file(&sock_path);
    }

    let listener = match UnixListener::bind(&sock_path) {
        Ok(l) => l,
        Err(_) => return,
    };
    let _ = fs::set_permissions(&sock_path, fs::Permissions::from_mode(0o600));
    if let Ok(meta) = fs::metadata(&sock_path) {
        shared.lock().unwrap().vencord_socket_inode = Some(meta.ino());
    }

    thread::spawn(move || {
        for conn in listener.incoming() {
            let Ok(stream) = conn else { continue };
            let _ = stream.set_write_timeout(Some(Duration::from_secs(COMPANION_WRITE_TIMEOUT_SECS)));
            let Ok(writer) = stream.try_clone() else { continue };
            let gen = {
                let mut st = shared.lock().unwrap();
                if let Some(old) = st.vencord_writer.take() {
                    let _ = old.shutdown(std::net::Shutdown::Both);
                }
                st.vencord_gen += 1;
                st.vencord_writer = Some(writer);
                st.vencord_gen
            };
            let sh = Arc::clone(&shared);
            thread::spawn(move || handle_vencord_client(sh, stream, gen));
        }
    });
}

fn handle_vencord_client(shared: Arc<Mutex<BridgeState>>, stream: UnixStream, gen: u64) {
    let mut reader = BufReader::with_capacity(16 * 1024, stream);
    let mut buf = Vec::with_capacity(4096);
    loop {
        buf.clear();
        let Ok(n) = reader.read_until(b'\n', &mut buf) else {
            break;
        };
        if n == 0 {
            break;
        }
        if buf.len() > COMPANION_READ_LIMIT {
            continue;
        }
        let Ok(line) = std::str::from_utf8(&buf) else {
            continue;
        };
        let Ok(msg) = json::parse(line.trim()) else {
            continue;
        };
        if msg.get_str("type") != "state" {
            continue;
        }
        let Some(data) = msg.get("state") else {
            continue;
        };
        if data.get("version").and_then(Val::as_i64) != Some(1)
            || data.get_str("backend") != "vencord"
        {
            continue;
        }
        // Stable canonical signature excluding "timestamp"
        let mut stable = Val::obj();
        if let Some(map) = data.as_obj() {
            for (k, v) in map {
                if k != "timestamp" {
                    stable.insert(k.clone(), v.clone());
                }
            }
        }
        let sig = stable.to_json();
        let mut st = shared.lock().unwrap();
        if st.vencord_gen != gen {
            break;
        }
        if sig == st.vencord_signature {
            continue;
        }
        if st.discord_writer.is_some() {
            st.close_discord();
        }
        st.pending.clear();
        st.vencord_active = true;
        st.vencord_signature = sig;
        emit("backend", &[("backend", Val::Str("vencord".to_string()))]);
        emit(
            "authenticated",
            &[("user", data.get("user").cloned().unwrap_or_else(Val::obj))],
        );
        emit(
            "voice_channel",
            &[
                ("channel", data.get("channel").cloned().unwrap_or(Val::Null)),
                ("users", data.get("users").cloned().unwrap_or_else(|| Val::Arr(vec![]))),
            ],
        );
        emit(
            "voice_settings",
            &[
                ("mute", Val::Bool(data.get_bool("mute"))),
                ("deaf", Val::Bool(data.get_bool("deaf"))),
            ],
        );
    }

    let reconnect = {
        let mut st = shared.lock().unwrap();
        if st.vencord_gen == gen {
            if let Some(w) = st.vencord_writer.take() {
                let _ = w.shutdown(std::net::Shutdown::Both);
            }
            if st.vencord_active {
                st.vencord_active = false;
                st.vencord_signature.clear();
                emit("disconnected", &[("reason", Val::Str("Vesktop companion stopped".to_string()))]);
                true
            } else {
                false
            }
        } else {
            false
        }
    };
    if reconnect {
        connect_discord(&shared);
    }
}

fn send_vencord_command(shared: &Arc<Mutex<BridgeState>>, args: &Val) {
    let mut payload = Val::obj();
    payload.insert("type", Val::Str("command".to_string()));
    if let Some(m) = args.as_obj() {
        for (k, v) in m {
            payload.insert(k.clone(), v.clone());
        }
    }
    let line = format!("{}\n", payload.to_json());
    let mut st = shared.lock().unwrap();
    let failed = if let Some(ref mut w) = st.vencord_writer {
        w.write_all(line.as_bytes()).and_then(|_| w.flush()).is_err()
    } else {
        false
    };
    if failed {
        emit(
            "companion_error",
            &[("message", Val::Str("Vesktop companion stopped reading".to_string()))],
        );
        if let Some(w) = st.vencord_writer.take() {
            let _ = w.shutdown(std::net::Shutdown::Both);
        }
    }
}

fn main() {
    let shared = Arc::new(Mutex::new(BridgeState::new()));
    start_vencord_server(Arc::clone(&shared));
    emit("ready", &[]);

    let stdin = io::stdin();
    for line_res in stdin.lock().lines() {
        let Ok(line) = line_res else { break };
        if line.trim().is_empty() {
            continue;
        }
        let Ok(msg) = json::parse(&line) else {
            emit("error", &[("message", Val::Str("Invalid bridge command".to_string()))]);
            continue;
        };
        match msg.get_str("cmd") {
            "connect" => {
                connect_discord(&shared);
            }
            "authorize" => {
                authorize_discord(&shared);
            }
            "set_voice_settings" => {
                let mut args = Val::obj();
                if let Some(m) = msg.as_obj() {
                    for k in ["mute", "deaf"] {
                        if let Some(v) = m.get(k) {
                            args.insert(k, Val::Bool(v.truthy()));
                        }
                    }
                }
                let is_vencord = shared.lock().unwrap().vencord_active;
                if is_vencord {
                    send_vencord_command(&shared, &args);
                } else {
                    let mut st = shared.lock().unwrap();
                    if st.discord_writer.is_some() {
                        st.command("SET_VOICE_SETTINGS", Some(args));
                    }
                }
            }
            "disconnect" => {
                shared.lock().unwrap().close_discord();
            }
            _ => {}
        }
    }

    // Cleanup on EOF (preserving replacement bridge's socket via inode check!)
    let mut st = shared.lock().unwrap();
    st.close_discord();
    if let Some(w) = st.vencord_writer.take() {
        let _ = w.shutdown(std::net::Shutdown::Both);
    }
    if let (Some(ref p), Some(ino)) = (&st.vencord_socket_path, st.vencord_socket_inode) {
        if let Ok(meta) = fs::metadata(p) {
            if meta.ino() == ino {
                let _ = fs::remove_file(p);
            }
        }
    }
}
