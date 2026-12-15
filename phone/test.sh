#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
sdk/test.sh
dir=../.build/phone-test
mkdir -p ../.build/phone
for art in club log; do
    rsvg-convert "$art.svg" | magick png:- -depth 8 "rgba:../.build/phone/$art.rgba"
done
cp "${CLUB_FONT:-/usr/share/fonts/TTF/DejaVuSans-Bold.ttf}" ../.build/phone/DejaVuSans-Bold.ttf
mkdir -p "$dir/src"
cp test.lock "$dir/Cargo.lock"
cat > "$dir/Cargo.toml" <<'TOML'
[package]
name = "phone-test"
version = "0.1.0"
edition = "2024"
[dependencies]
fontdue = "0.9.5"
TOML
{
echo '#![allow(dead_code,unused_imports)]'
echo 'fn home()->std::path::PathBuf {std::path::PathBuf::new()}'
sed -e "s@../../club.rgba@../../phone/club.rgba@g;s@../../log.rgba@../../phone/log.rgba@g" -e '/^use crate::phone_screen/d' -e '/^pub fn start()/,$d' apps.rs
cat <<'RS'
fn main(){
 let font=Font::from_bytes(include_bytes!("../../phone/DejaVuSans-Bold.ttf").as_slice(),FontSettings::default()).unwrap();
 let data=include_str!("../../phone.txt");
 let tabs=parse(data);
 let mut nav=Nav::default();
 let draw=|n:&str,v:&Nav|{
    let frame=render(&font,0,&tabs,v);
    assert_eq!(frame.len(),432*768*4);
    std::fs::write(format!("{n}.bgra"),frame).unwrap();
 };
 assert_eq!(tabs.len(),5);
 assert_eq!(tabs[0].name,"Overview");
 draw("home",&nav);
 if !tabs[0].buttons.is_empty(){
    nav.apply(&tabs,13);assert!(nav.action(&tabs).is_some());
    nav.apply(&tabs,27);assert!(nav.action(&tabs).is_none());
 }
 nav.apply(&tabs,39);
 let species=&tabs[1];
 assert_eq!(species.entries.len(),35);
 assert_eq!(species.entries.iter().filter(|e|e.0=="~").count(),31);
 for n in 0..4{
    assert_eq!(nav.item,n);
    assert!(nav.apply(&tabs,13));
    assert!(nav.detail);
    draw("detail",&nav);
    if species.entries[n].0.starts_with("Stoplight Parrotfish") {
        assert_eq!(species.entries[n].1[1],"1 lb 4 oz");
        assert_eq!(species.entries[n].1[3],"2 lb 5 oz");
    }
    assert!(nav.apply(&tabs,27));
    assert!(nav.apply(&tabs,40));
 }
 assert_eq!(nav.item,0);
 for expected in ["Atlantic Spadefish","Atlantic Spadefish","Common Snook","Common Snook"]{
    let ix=sorted(species,nav.sort);
    assert!(species.entries[ix[0]].0.starts_with(expected));
    assert!(ix[4..].iter().all(|i|species.entries[*i].0=="~"));
    draw("species",&nav);
    nav.apply(&tabs,88);
 }
 for name in ["Cooler","Competition","Quests","Overview"] {
    nav.apply(&tabs,39);
    assert_eq!(tabs[nav.tab].name,name);
    draw(name,&nav);
 }
 let cooler=parse(include_str!("../../cooler.txt"));
 let mut view=Nav{tab:2,..Nav::default()};
 view.apply(&cooler,13);
 assert!(view.confirm.is_none() && view.action(&cooler).is_none());
 std::fs::write("Cooler.bgra",render(&font,0,&cooler,&view)).unwrap();
 view.apply(&cooler,40);
 view.apply(&cooler,13);
 assert!(view.action(&cooler).unwrap().ends_with(" expand"));
 let locked=parse("@Species\n>~\n>~");
 let mut other=Nav::default();
 other.apply(&locked,13);assert!(!other.detail);
 assert!(!nav.apply(&tabs,27));
 assert_eq!(render(&font,1,&parse(include_str!("../../logbook.txt")),&Nav::default()).len(),432*768*4);
 // P01: the generic demo view draws through the unchanged renderer, read-only in slot two.
 let demo=parse(include_str!("../../../phone/sdk/fixtures/views/tideboard.txt"));
 assert_eq!(demo.iter().map(|t|t.name).collect::<Vec<_>>(),["Tides","Spots","Board"]);
 let mut dn=Nav::default();
 for name in ["demo-tides","demo-spots","demo-board"]{
    std::fs::write(format!("{name}.bgra"),render(&font,1,&demo,&dn)).unwrap();
    dn.apply(&demo,39);
 }
 assert_eq!(dn.tab,0);
 println!("Phone render and navigation OK, all tabs, sort modes, locked entries, log and P01 demo");
}
RS
} > "$dir/src/main.rs"
cd "$dir"; cargo run --locked --quiet
for name in home species detail Cooler Competition Quests; do
  magick -depth 8 -size 432x768 "bgra:$name.bgra" "$name.png"
done
for name in demo-tides demo-spots demo-board; do
  magick -depth 8 -size 432x768 "bgra:$name.bgra" "$name.png"
done
magick montage demo-tides.png demo-spots.png demo-board.png -tile 3x1 -geometry 258x459+2+0 -background black demo.png
magick montage home.png species.png detail.png Cooler.png Competition.png Quests.png -tile 3x2 -geometry 258x459+2+0 -background black check.png
