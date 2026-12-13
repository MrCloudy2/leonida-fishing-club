from pathlib import Path
import sys
dest=Path(sys.argv[1])
def change(path,*pairs):
    p=dest/path
    s=p.read_text()
    for before,after in pairs:
        assert before in s,before
        s=s.replace(before,after)
    p.write_text(s)
change('Cargo.toml',('name = "larp_phone_web"','name = "club_phone"'),('[dependencies]', '[dependencies]\nfontdue = "0.9.3"'))
change('src/lib.rs',('LARP_PHONE_WEB','CLUB_PHONE'))
change('src/phone_yt/mod.rs',('mod webview;', 'mod webview;\nmod apps;'),('webview::start_background_thread();','apps::start();'),('WebView2 thread started','local phone apps started'))
change('src/phone_yt/hooks.rs',('static LABEL: &[u8] = b"YouTube\\0";','let label = super::apps::title(if FOCUSED_CUSTOM_APP.load(Ordering::Acquire)==2 {1} else {0}).to_bytes_with_nul();'),('LABEL.as_ptr()', 'label.as_ptr()'),('LABEL.len()', 'label.len()'),('c"YouTube".as_ptr()', 'super::apps::title(0).as_ptr()'),('c"DuckDuckGo".as_ptr()', 'super::apps::title(1).as_ptr()'))
(dest/'src/phone_yt/icon.rs').write_text('''pub(super) const ICON_SIZE: u16 = 256;
pub(super) fn generate_youtube_icon_rgba8() -> Box<[u8]> { super::apps::icon(0) }
pub(super) fn generate_duckduckgo_icon_rgba8() -> Box<[u8]> { super::apps::icon(1) }
''')
change('src/input.rs',('let dx = (buttons & RIGHT', '''for (button,vk) in [(LEFT,0x25),(RIGHT,0x27)] {
                if pressed & button != 0 {phone_screen::push_input(PhoneInput::Key{vk,down:true});}
            }
            let dx = (buttons & RIGHT'''))
change('src/lib.rs', ('"larp-phone-web"', '"club-phone"'))
change('src/input.rs',('if wparam == VK_ESCAPE {\n                phone_screen::open_app(phone_screen::PhoneApp::None);','if wparam == VK_ESCAPE {\n                phone_screen::push_input(PhoneInput::PadBack);'))
p=dest/'src/phone_screen.rs'
s=p.read_text()
a=s.index('    let mut base_col = match app',s.index('fn sample_splash_bgra'))
b=s.index('    // Animated circular loading spinner',a)
s=s[:a]+'''    let mut base_col=lerp_rgb((0.028,0.07,0.12),(0.06,0.24,0.26),(1.-dist/360.).clamp(0.,1.));
    if fx.abs()<128. && fy.abs()<128. {
        let rgba=match app {
            PhoneApp::DuckDuckGo=>include_bytes!("../log.rgba"),
            _=>include_bytes!("../club.rgba"),
        };
        let idx=4*((fy+128.) as usize*256+(fx+128.) as usize);
        if let Some(pixel)=rgba.get(idx..idx+4) {
            let f=|i:usize| pixel[i] as f32/255.;
            base_col=lerp_rgb(base_col,(f(0),f(1),f(2)),f(3));
        }
    }

'''+s[b:]
p.write_text(s.replace('(0.96, 0.96, 0.98)','(0.39, 0.93, 0.8)').replace('let show_cursor = cursor.2 && !show_splash;', 'let show_cursor = false;'))
# Held Return must not also confirm the selected purchase.
change('src/input.rs',('if wparam == VK_ESCAPE {','if (wparam==13 || wparam==88) && lparam & (1<<30)!=0 {return Some(0);}\n            if wparam == VK_ESCAPE {'))
# Reuse values already read by the phone module. Keep game calls and their results intact.
change('src/phone_yt/mod.rs', ('mod apps;', 'mod apps;\nmod hud_probe;'),
       ('apps::start();','hud_probe::start();\n    apps::start();'))
change('src/phone_yt/hooks.rs',
       ('let pair = (parent_hash, child_hash);',
        'super::hud_probe::observe("node",parent_hash,child_hash,handle);\n        let pair = (parent_hash, child_hash);'),
       ('let key = (channel_hash, ev.event_type, ev.hash_param);',
        'super::hud_probe::observe("event",channel_hash,ev.event_type,ev.hash_param);\n            let key = (channel_hash, ev.event_type, ev.hash_param);'),
       ('let hit_phone_app = w.iter()', 'super::hud_probe::observe("item",vtbl_rva as u32,count_before,w[0]);\n    let hit_phone_app = w.iter()'))
