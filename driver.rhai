// kroma Device Pack driver for AULA F75
// Supports:
//   - Wired USB (258A:010C, 520-byte feature report 0x06)
//   - Wireless 2.4 GHz dongle (3554:FA09, CDev3632 20-byte protocol on if=1 usage_page=0xFF02)

state_set("handle", 0);
state_set("mode", "disconnected");
state_set("last_profile", []);


fn effect_offset(id) {
    if id >= 1 && id <= 18 {
        66 + (id - 1) * 2
    } else {
        -1
    }
}

fn crc_3632(pkt) {
    let sum = 0;
    for i in 0..19 {
        sum = (sum + pkt[i]) & 0xFF;
    }
    sum
}

fn read_cmd_3632(cmd, out_len) {
    let handle = state_get("handle");
    hid_drain(handle, 64);
    let req = bytes_new(20);
    req[0] = 0x13;
    req[1] = cmd;
    req[2] = 0x01;
    req[3] = 0x00;
    req[4] = 0x00;
    req[19] = crc_3632(req);
    if !hid_write(handle, req) {
        return [];
    }

    let expected = (out_len + 13) / 14;
    let out = bytes_new(out_len);
    let got = [];
    for _i in 0..expected { got.push(false); }
    let received = 0;
    let max_end = 0;

    for _iter in 0..32 {
        let rbuf = hid_read_timeout(handle, 64, 120);
        if rbuf.len() < 5 { break; }
        let r_cmd = rbuf[1] & 0x7F;
        if r_cmd != cmd { continue; }
        if (rbuf[1] & 0x80) != 0 { return []; }
        let total = rbuf[2] & 0x7F;
        let idx = rbuf[3];
        let chunk = rbuf[4] & 0x0F;
        if chunk > 14 { chunk = 14; }
        let dst = idx * 14;
        if idx < expected && !got[idx] && 5 + chunk <= rbuf.len() && dst < out_len {
            let n = chunk;
            if dst + n > out_len { n = out_len - dst; }
            for j in 0..n {
                out[dst + j] = rbuf[5 + j];
            }
            got[idx] = true;
            received += 1;
            if dst + n > max_end { max_end = dst + n; }
        }
        if total > 0 {
            let need = if total < expected { total } else { expected };
            if received >= need { break; }
        }
    }
    if received < expected { return []; }
    out.truncate(max_end);
    out
}

fn write_cmd_3632(cmd, payload) {
    let handle = state_get("handle");
    let plen = payload.len();
    let total = (plen + 13) / 14;
    for idx in 0..total {
        let start = idx * 14;
        let chunk = plen - start;
        if chunk > 14 { chunk = 14; }
        let pkt = bytes_new(20);
        pkt[0] = 0x13;
        pkt[1] = cmd;
        pkt[2] = total;
        pkt[3] = idx;
        pkt[4] = chunk;
        for j in 0..chunk {
            pkt[5 + j] = payload[start + j];
        }
        pkt[19] = crc_3632(pkt);
        if !hid_write(handle, pkt) {
            return false;
        }
        for _r in 0..4 {
            let ack = hid_read_timeout(handle, 64, 60);
            if ack.len() >= 5 && (ack[1] & 0x7F) == cmd {
                break;
            }
        }
        sleep_ms(6);
    }
    true
}

fn send_feature_retry(buf) {
    let handle = state_get("handle");
    for attempt in 0..3 {
        if hid_send_feature(handle, buf) {
            return true;
        }
        if attempt < 2 { sleep_ms(70); }
    }
    false
}

fn read_profile() {
    let mode = state_get("mode");
    let handle = state_get("handle");
    if mode == "2.4g" {
        for attempt in 0..2 {
            let data = read_cmd_3632(0x44, 128);
            if data.len() >= 128 && data[126] == 0x5A && data[127] == 0xA5 {
                let resp = bytes_new(520);
                resp[0] = 0x06;
                resp[1] = 0x84;
                for i in 0..128 {
                    resp[8 + i] = data[i];
                }
                return resp;
            }
            if attempt == 0 { sleep_ms(60); }
        }
        return [];
    }

    let cmd = bytes_new(520);
    cmd[0] = 0x06;
    cmd[1] = 0x84;
    cmd[4] = 0x01;
    cmd[6] = 0x80;
    if !send_feature_retry(cmd) {
        return [];
    }
    sleep_ms(50);
    let resp = hid_get_feature(handle, 0x06, 520);
    if resp.len() < 136 || resp[1] != 0x84 {
        return [];
    }
    resp
}

fn send_profile(cfg) {
    let mode = state_get("mode");
    if mode == "2.4g" {
        let payload = bytes_new(128);
        for i in 0..128 {
            payload[i] = cfg[8 + i];
        }
        payload[126] = 0x5A;
        payload[127] = 0xA5;
        if !write_cmd_3632(0x04, payload) {
            return false;
        }
        cfg[1] = 0x84;
        state_set("last_profile", cfg);
        return true;
    }

    let cmd = bytes_new(520);
    for i in 0..136 {
        cmd[i] = cfg[i];
    }
    cmd[0] = 0x06;
    cmd[1] = 0x04;
    cmd[136] = 0x5A;
    cmd[137] = 0xA5;
    if !send_feature_retry(cmd) {
        return false;
    }
    sleep_ms(50);
    cfg[1] = 0x84;
    state_set("last_profile", cfg);
    true
}

fn connect() {
    disconnect();

    // 1) Wired USB (258A:010C)
    // Один канал handle (0x06, 520 байт): и для профиля (cmd=0x84/0x04), и для Music Sync (cmd=0x08).
    let wired = hid_list(0x258A, 0x010C);
    let fallback = 0;
    for dev in wired {
        if dev.usage_page < 0xFF00 { continue; }
        let h = hid_open(dev.path);
        if h == 0 { continue; }
        let probe = hid_get_feature(h, 0x06, 520);
        if probe.len() > 0 {
            if fallback != 0 { hid_close(fallback); }
            state_set("handle", h);
            state_set("mode", "usb");
            log("AULA F75 connected via USB");
            return true;
        }
        if fallback == 0 {
            fallback = h;
        } else {
            hid_close(h);
        }
    }
    if fallback != 0 {
        state_set("handle", fallback);
        state_set("mode", "usb");
        log("AULA F75 connected via USB (fallback)");
        return true;
    }

    // 2) Wireless 2.4 GHz (3554:FA09, CDev3632 on usage_page=0xFF02)
    let wireless = hid_list(0x3554, 0xFA09);
    for dev in wireless {
        if dev.usage_page != 0xFF02 { continue; }
        let h = hid_open(dev.path);
        if h == 0 { continue; }
        state_set("handle", h);
        state_set("mode", "2.4g");
        let test = read_cmd_3632(0x44, 128);
        if test.len() >= 128 {
            sleep_ms(30);
            log("AULA F75 connected via 2.4G CDev3632");
            return true;
        }
        hid_close(h);
        state_set("handle", 0);
    }

    state_set("mode", "disconnected");
    false
}

fn disconnect() {
    let handle = state_get("handle");
    if handle != 0 {
        hid_close(handle);
        state_set("handle", 0);
    }
    state_set("mode", "disconnected");
    state_set("last_profile", []);
}

fn read_state() {
    let st = #{ mode: state_get("mode") };
    let prof = read_profile();
    if prof.len() < 136 {
        return st;
    }
    state_set("last_profile", prof);
    let eff = prof[18];
    st.effect_id = eff;
    let base = effect_offset(eff);
    if base >= 0 {
        let br = prof[base];
        if br > 9 { br = 9; }
        let sp = (prof[base + 1] >> 4) & 0x0F;
        if sp > 4 { sp = 4; }
        st.brightness = br;
        st.speed = sp;
        st.colorful = (prof[base + 1] & 0x0F) != 0;
    }
    st.sleep_hw = prof[32];
    st
}

fn poll_sync() {
    let handle = state_get("handle");
    let mode = state_get("mode");
    let last_profile = state_get("last_profile");
    if handle == 0 || mode == "2.4g" { return #{}; }
    let curr = read_profile();
    if curr.len() < 136 { return #{}; }
    let changed = #{};
    if last_profile.len() >= 136 {
        let eff = curr[18];
        if eff != last_profile[18] { changed.effect_id = eff; }
        let base = effect_offset(eff);
        if base >= 0 {
            if curr[base] != last_profile[base] {
                let br = curr[base];
                if br > 9 { br = 9; }
                changed.brightness = br;
            }
            if curr[base + 1] != last_profile[base + 1] {
                let sp = (curr[base + 1] >> 4) & 0x0F;
                if sp > 4 { sp = 4; }
                changed.speed = sp;
                changed.colorful = (curr[base + 1] & 0x0F) != 0;
            }
        }
        if curr[32] != last_profile[32] {
            changed.sleep_hw = curr[32];
        }
    }
    state_set("last_profile", curr);
    changed
}

fn set_brightness(level) {
    if level < 0 { level = 0; }
    if level > 9 { level = 9; }
    let cfg = read_profile();
    if cfg.len() < 136 { throw "read_profile failed"; }
    for id in 1..=18 {
        let base = effect_offset(id);
        cfg[base] = level;
    }
    if !send_profile(cfg) { throw "send_profile failed"; }
}

fn set_effect(effect_id) {
    let cfg = read_profile();
    if cfg.len() < 136 { throw "read_profile failed"; }
    cfg[17] = if effect_id == 21 { 0x01 } else { 0x00 };
    cfg[18] = effect_id;
    if !send_profile(cfg) { throw "send_profile failed"; }
}

fn set_speed(speed) {
    if speed < 0 { speed = 0; }
    if speed > 4 { speed = 4; }
    let cfg = read_profile();
    if cfg.len() < 136 { throw "read_profile failed"; }
    for id in 1..=18 {
        let base = effect_offset(id);
        cfg[base + 1] = (cfg[base + 1] & 0x0F) | (speed << 4);
    }
    if !send_profile(cfg) { throw "send_profile failed"; }
}

fn set_colorful(enabled) {
    let cfg = read_profile();
    if cfg.len() < 136 { throw "read_profile failed"; }
    let bits = if enabled { 0x07 } else { 0x00 };
    for id in 1..=18 {
        if id == 3 || id == 15 || id == 16 || id == 17 { continue; }
        let base = effect_offset(id);
        cfg[base + 1] = (cfg[base + 1] & 0xF0) | bits;
    }
    if !send_profile(cfg) { throw "send_profile failed"; }
}

fn set_color(r, g, b) {
    let mode = state_get("mode");
    let lr = srgb_to_led(r);
    let lg = srgb_to_led(g);
    let lb = srgb_to_led(b);
    if mode == "2.4g" {
        let payload = bytes_new(512);
        let i = 21;
        while i < 21 + 270 {
            payload[i] = lr;
            payload[i + 1] = lg;
            payload[i + 2] = lb;
            i += 3;
        }
        payload[506] = 0x5A;
        payload[507] = 0xA5;
        if !write_cmd_3632(0x09, payload) { throw "SetLedRgbTab failed"; }
        return;
    }

    let cmd = bytes_new(520);
    cmd[0] = 0x06;
    cmd[1] = 0x0A;
    cmd[4] = 0x01;
    cmd[7] = 0x02;
    let i = 29;
    while i < 29 + 270 {
        cmd[i] = lr;
        cmd[i + 1] = lg;
        cmd[i + 2] = lb;
        i += 3;
    }
    cmd[514] = 0x5A;
    cmd[515] = 0xA5;
    let handle = state_get("handle");
    if !hid_send_feature(handle, cmd) { throw "set_color failed"; }
    sleep_ms(50);
}

fn set_key_colors(colors) {
    let mode = state_get("mode");
    let plane = 126;
    if mode == "2.4g" {
        let payload = bytes_new(512);
        for item in colors {
            let idx = item.led;
            if idx >= 0 && idx < plane {
                payload[idx] = srgb_to_led(item.r);
                payload[plane + idx] = srgb_to_led(item.g);
                payload[plane * 2 + idx] = srgb_to_led(item.b);
            }
        }
        payload[506] = 0x5A;
        payload[507] = 0xA5;
        if !write_cmd_3632(0x02, payload) { throw "SetGame failed"; }
        return;
    }

    let cmd = bytes_new(520);
    cmd[0] = 0x06;
    cmd[1] = 0x06;
    cmd[4] = 0x01;
    cmd[7] = 0x02;
    for item in colors {
        let idx = item.led;
        if idx >= 0 && idx < plane {
            cmd[8 + idx] = srgb_to_led(item.r);
            cmd[8 + plane + idx] = srgb_to_led(item.g);
            cmd[8 + plane * 2 + idx] = srgb_to_led(item.b);
        }
    }
    cmd[514] = 0x5A;
    cmd[515] = 0xA5;
    if !send_feature_retry(cmd) { throw "SetGame failed"; }
}

// Быстрая спецификация Music Sync для zero-allocation отправки прямо из Rust:
// Feature Report 0x06 (520 байт), заголовок: 06 08 00 00 01 00 7A 01
fn music_spec() {
    #{
        report_len: 520,
        header: [0x06, 0x08, 0x00, 0x00, 0x01, 0x00, 0x7A, 0x01],
        payload_offset: 8,
        max_leds: 126
    }
}

// Официальный RAM-поток Music Sync, снятый с USB (Wireshark / aula.pcapng):
// Feature Report 0x06 (520 байт), заголовок: 06 08 00 00 01 00 7A 01
// Далее 126 × 3 RGB-байт начиная с buf[8] (по 4 + 4 байта заголовка), ~21 fps.
fn set_music_colors(colors) {
    let mode = state_get("mode");
    let handle = state_get("handle");
    if handle == 0 || mode != "usb" {
        return;
    }
    let buf = bytes_new(520);
    buf[0] = 0x06;
    buf[1] = 0x08;
    buf[4] = 0x01;
    buf[6] = 0x7A;
    buf[7] = 0x01;
    for item in colors {
        let idx = item.led;
        if idx >= 0 && idx < 126 {
            let base = 8 + idx * 3;
            buf[base] = srgb_to_led(item.r);
            buf[base + 1] = srgb_to_led(item.g);
            buf[base + 2] = srgb_to_led(item.b);
        }
    }
    hid_send_feature(handle, buf);
}

fn set_sleep(hw_value) {
    let cfg = read_profile();
    if cfg.len() < 136 { throw "read_profile failed"; }
    cfg[32] = hw_value;
    if !send_profile(cfg) { throw "set_sleep failed"; }
}

fn reset_device() {
    let cmd = bytes_new(520);
    cmd[0] = 0x06;
    cmd[1] = 0x11;
    cmd[4] = 0x01;
    cmd[6] = 0x01;
    if !send_feature_retry(cmd) { throw "reset failed"; }
    sleep_ms(250);
    state_set("last_profile", []);
}
