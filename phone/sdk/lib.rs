// SPDX-License-Identifier: GPL-3.0-only
//! P01 offline phone-app SDK prototype. Part of the GPL phone component.
//!
//! Not compiled into club_phone.dll: build.sh and prepare.py do not copy this
//! directory, so production behaviour is unchanged. Pure logic, no I/O, no game
//! calls. The host adapter (apps.rs) would read files and pass bytes in.
//!
//! Nothing in this file names a particular app. App-specific defaults come from
//! the caller through [`registry::Legacy`].

/// App registration. Versioned `mods/phone-apps.txt`.
pub mod registry {
    /// Largest registry file the host reads. Longer files are refused.
    pub const MAX_BYTES: usize = 4096;
    /// Registered apps the host keeps. Further entries are reported and skipped.
    pub const MAX_APPS: usize = 8;
    /// Phone tiles the renderer can replace (two in larp-phone-mod 4406d43).
    pub const SLOTS: usize = 2;
    /// Highest registry format this host understands.
    pub const VERSION: u32 = 2;

    #[derive(Clone, Debug, PartialEq, Eq)]
    pub struct App {
        pub id: String,
        pub title: String,
        pub dir: String,
        pub view: String,
        /// May send confirmed action rows to `<dir>/action.txt`.
        pub actions: bool,
    }

    impl App {
        /// View path relative to mods/scripts.
        pub fn view_path(&self) -> String {
            format!("{}/{}", self.dir, self.view)
        }
        /// The only file this app's actions can ever reach.
        pub fn action_path(&self) -> String {
            format!("{}/action.txt", self.dir)
        }
    }

    #[derive(Clone, Copy, Debug, PartialEq, Eq)]
    pub enum Problem {
        TooLarge,
        NotUtf8,
        UnsupportedVersion,
        BadHeader,
        Malformed,
        UnknownKey,
        RepeatedKey,
        MissingKey,
        BadId,
        BadTitle,
        BadPath,
        BadFlag,
        DuplicateId,
        DuplicateView,
        /// Another app already owns actions for this folder. Entry kept read-only.
        ActionsOwned,
        /// Actions asked for in a host-reserved folder without the exact host
        /// binding (other id, other view or another letter case). Entry kept read-only.
        ReservedFolder,
        /// A host-bound id registered for a different view. Entry refused.
        ReservedId,
        OverCapacity,
        /// Valid, but both tiles are taken.
        NoTile,
        /// v1 line invalid, slot default used (production behaviour).
        DefaultUsed,
    }

    #[derive(Clone, Debug, PartialEq, Eq)]
    pub struct Diagnostic {
        /// 1-based line, 0 for the whole file.
        pub line: usize,
        pub problem: Problem,
    }

    /// Host policy supplied by the build, not by the SDK.
    ///
    /// Trust boundary: the registry file is user-editable and untrusted. Only
    /// `bindings` can grant actions in a folder that contains a bound view, and
    /// only to the exact id and the exact view spelling, whatever the file order.
    pub struct Legacy<'a> {
        /// v1 slot defaults in `Title|Folder|file.txt` form.
        pub slots: [&'a str; SLOTS],
        /// Stable IDs for the v1 defaults, same order as `slots`.
        pub ids: [&'a str; SLOTS],
        /// Approved action owners as `(id, "Folder/view.txt")`. Their folders are
        /// reserved, compared without letter case because Windows folds case.
        pub bindings: &'a [(&'a str, &'a str)],
    }

    impl Legacy<'_> {
        fn bound(&self, id: &str, path: &str) -> bool {
            self.bindings.iter().any(|&(i, p)| i == id && p == path)
        }
        fn bound_path(&self, path: &str) -> Option<&str> {
            self.bindings.iter().find(|b| b.1 == path).map(|b| b.0)
        }
        fn reserved(&self, dir: &str) -> bool {
            self.bindings.iter().any(|b| b.1.split('/').next().is_some_and(|d| d.eq_ignore_ascii_case(dir)))
        }
        fn reserved_id(&self, id: &str) -> Option<&str> {
            self.bindings.iter().find(|b| b.0 == id).map(|b| b.1)
        }
    }

    /// Same file on Windows: compare paths and folders without ASCII case.
    fn same(a: &str, b: &str) -> bool {
        a.eq_ignore_ascii_case(b)
    }

    #[derive(Clone, Debug, Default)]
    pub struct Registry {
        pub version: u32,
        pub apps: Vec<App>,
        /// Index into `apps` for each phone tile.
        pub tiles: Vec<usize>,
        pub diagnostics: Vec<Diagnostic>,
    }

    impl Registry {
        pub fn tile(&self, slot: usize) -> Option<&App> {
            self.tiles.get(slot).map(|&i| &self.apps[i])
        }
        pub fn by_id(&self, id: &str) -> Option<&App> {
            self.apps.iter().find(|a| a.id == id)
        }
        fn problem(&mut self, line: usize, problem: Problem) {
            self.diagnostics.push(Diagnostic { line, problem });
        }
    }

    /// `[a-z0-9_]{1,23}`, the FruitBasket slug rule.
    pub fn valid_id(s: &str) -> bool {
        (1..=23).contains(&s.len())
            && s.bytes().all(|b| b.is_ascii_lowercase() || b.is_ascii_digit() || b == b'_')
    }
    /// Printable ASCII, 1–18 bytes (renderer title width).
    pub fn valid_title(s: &str) -> bool {
        (1..=18).contains(&s.len()) && s.bytes().all(|b| b.is_ascii_graphic() || b == b' ')
    }
    /// Folder or file stem: `[A-Za-z0-9_-]{1,48}`. No separators, dots or traversal.
    pub fn valid_name(s: &str) -> bool {
        (1..=48).contains(&s.len())
            && s.bytes().all(|b| b.is_ascii_alphanumeric() || b == b'_' || b == b'-')
    }
    pub fn valid_view(s: &str) -> bool {
        s.strip_suffix(".txt").is_some_and(valid_name)
    }

    fn legacy_line(line: &str) -> Option<(&str, &str, &str)> {
        let f: Vec<_> = line.split('|').collect();
        (f.len() == 3 && valid_title(f[0]) && valid_name(f[1]) && valid_view(f[2]))
            .then(|| (f[0], f[1], f[2]))
    }

    fn legacy_app(id: &str, line: &str, legacy: &Legacy) -> App {
        let (title, dir, view) = legacy_line(line).expect("host default must be valid");
        let path = format!("{dir}/{view}");
        App {
            id: id.into(),
            title: title.into(),
            dir: dir.into(),
            view: view.into(),
            actions: legacy.bound(id, &path),
        }
    }

    fn defaults(reg: &mut Registry, legacy: &Legacy) {
        reg.apps = (0..SLOTS).map(|i| legacy_app(legacy.ids[i], legacy.slots[i], legacy)).collect();
        reg.tiles = (0..SLOTS).collect();
    }

    /// Parse the registry. `None` means the file is absent.
    ///
    /// * No header: v1, parsed exactly like apps.rs at a5ad581. Line *n* is
    ///   slot *n*; an invalid or missing line falls back to that slot's default.
    /// * `#phone-apps 2`: one `key=value|…` entry per line, first valid entry wins.
    /// * Any other version: refused as a whole, defaults used. Never guess.
    pub fn parse(file: Option<&[u8]>, legacy: &Legacy) -> Registry {
        let mut reg = Registry { version: 1, ..Registry::default() };
        let Some(bytes) = file else {
            defaults(&mut reg, legacy);
            return reg;
        };
        if bytes.len() > MAX_BYTES {
            reg.problem(0, Problem::TooLarge);
            defaults(&mut reg, legacy);
            return reg;
        }
        let Ok(text) = std::str::from_utf8(bytes) else {
            reg.problem(0, Problem::NotUtf8);
            defaults(&mut reg, legacy);
            return reg;
        };
        let text = text.strip_prefix('\u{feff}').unwrap_or(text);
        let first = text.lines().next().unwrap_or("");
        if let Some(v) = first.strip_prefix("#phone-apps") {
            match v.trim().parse::<u32>() {
                Ok(2) => v2(&mut reg, text, legacy),
                Ok(_) => {
                    reg.problem(1, Problem::UnsupportedVersion);
                    defaults(&mut reg, legacy);
                }
                Err(_) => {
                    reg.problem(1, Problem::BadHeader);
                    defaults(&mut reg, legacy);
                }
            }
            return reg;
        }
        // v1: production semantics, including per-slot fallback.
        for i in 0..SLOTS {
            let line = text.lines().nth(i);
            let chosen = match line.and_then(legacy_line) {
                Some(_) => line.unwrap(),
                None => {
                    if line.is_some() {
                        reg.problem(i + 1, Problem::DefaultUsed);
                    }
                    legacy.slots[i]
                }
            };
            // v1 identity is the view path, as in apps.rs: an exact bound path keeps
            // its binding (a renamed title included). Other custom lines get a
            // derived id and stay read-only. Case aliases are not exact.
            let (_, dir, view) = legacy_line(chosen).unwrap();
            let path = format!("{dir}/{view}");
            let id = match legacy.bound_path(&path) {
                Some(id) => id.to_string(),
                None if chosen == legacy.slots[i] => legacy.ids[i].to_string(),
                None => format!("v1_slot{}", i + 1),
            };
            let mut app = legacy_app(&id, chosen, legacy);
            // apps.rs lets both tiles write when both show the bound view. Keep one owner.
            if reg.apps.iter().any(|a| a.id == app.id) {
                if app.actions {
                    reg.problem(i + 1, Problem::ActionsOwned);
                }
                app.id = format!("v1_slot{}", i + 1);
                app.actions = false;
            }
            reg.apps.push(app);
            reg.tiles.push(i);
        }
        reg
    }

    fn v2(reg: &mut Registry, text: &str, legacy: &Legacy) {
        reg.version = 2;
        for (n, line) in text.lines().enumerate().skip(1) {
            let n = n + 1;
            let line = line.trim_end();
            if line.is_empty() || line.starts_with('#') {
                continue;
            }
            let app = match entry(line) {
                Ok(app) => app,
                Err(p) => {
                    reg.problem(n, p);
                    continue;
                }
            };
            if reg.apps.len() == MAX_APPS {
                reg.problem(n, Problem::OverCapacity);
                continue;
            }
            if legacy.reserved_id(&app.id).is_some_and(|p| p != app.view_path()) {
                reg.problem(n, Problem::ReservedId);
                continue;
            }
            if reg.apps.iter().any(|a| a.id == app.id) {
                reg.problem(n, Problem::DuplicateId);
                continue;
            }
            if reg.apps.iter().any(|a| same(&a.view_path(), &app.view_path())) {
                reg.problem(n, Problem::DuplicateView);
                continue;
            }
            let mut app = app;
            if app.actions && legacy.reserved(&app.dir) && !legacy.bound(&app.id, &app.view_path()) {
                reg.problem(n, Problem::ReservedFolder);
                app.actions = false;
            }
            if app.actions && reg.apps.iter().any(|a| a.actions && same(&a.dir, &app.dir)) {
                reg.problem(n, Problem::ActionsOwned);
                app.actions = false;
            }
            if reg.tiles.len() < SLOTS {
                reg.tiles.push(reg.apps.len());
            } else {
                reg.problem(n, Problem::NoTile);
            }
            reg.apps.push(app);
        }
        // Fill free tiles with host defaults that do not clash with a registered app.
        for i in 0..SLOTS {
            if reg.tiles.len() == SLOTS {
                break;
            }
            let app = legacy_app(legacy.ids[i], legacy.slots[i], legacy);
            let clash = reg.apps.iter().any(|a| {
                a.id == app.id
                    || same(&a.view_path(), &app.view_path())
                    || (app.actions && a.actions && same(&a.dir, &app.dir))
            });
            if !clash && reg.apps.len() < MAX_APPS {
                reg.tiles.push(reg.apps.len());
                reg.apps.push(app);
            }
        }
    }

    fn entry(line: &str) -> Result<App, Problem> {
        let mut id = None;
        let mut title = None;
        let mut dir = None;
        let mut view = None;
        let mut actions = None;
        for field in line.split('|') {
            let (k, v) = field.split_once('=').ok_or(Problem::Malformed)?;
            let slot = match k {
                "id" => &mut id,
                "title" => &mut title,
                "dir" => &mut dir,
                "view" => &mut view,
                "actions" => &mut actions,
                // Unknown keys could be capabilities from a newer format. Fail closed.
                _ => return Err(Problem::UnknownKey),
            };
            if slot.replace(v).is_some() {
                return Err(Problem::RepeatedKey);
            }
        }
        let (Some(id), Some(title), Some(dir), Some(view)) = (id, title, dir, view) else {
            return Err(Problem::MissingKey);
        };
        if !valid_id(id) {
            return Err(Problem::BadId);
        }
        if !valid_title(title) {
            return Err(Problem::BadTitle);
        }
        if !valid_name(dir) || !valid_view(view) {
            return Err(Problem::BadPath);
        }
        let actions = match actions {
            None | Some("0") => false,
            Some("1") => true,
            Some(_) => return Err(Problem::BadFlag),
        };
        Ok(App { id: id.into(), title: title.into(), dir: dir.into(), view: view.into(), actions })
    }
}

/// The text view format shared with apps.rs, without app-specific layouts.
///
/// Card grammar (format 3, inside any tab): `*style|key|title|badge` starts a selectable card.
/// After it, `:text` lines are the card face shown in the list, `!id|label` (or `!+id|label` for
/// a single-press action, `!|label|reason` for a disabled one) are the actions on the card's
/// own page, and every other line is a row of that page. Tabs without cards keep the 0.3 rows,
/// entries and bottom buttons.
pub mod view {
    /// Bytes read from a view per refresh. Card views carry one page per species.
    pub const MAX_BYTES: usize = 65536;
    pub const MAX_TABS: usize = 5;

    #[derive(Clone, Copy, Debug, PartialEq, Eq)]
    pub struct Button<'a> {
        pub id: &'a str,
        pub label: &'a str,
        /// Sent on the first press (navigation, markers). Everything else needs a second press.
        pub instant: bool,
    }

    #[derive(Default, Debug)]
    pub struct Card<'a> {
        pub style: &'a str,
        pub key: &'a str,
        pub title: &'a str,
        pub badge: &'a str,
        pub face: Vec<&'a str>,
        pub rows: Vec<&'a str>,
        pub buttons: Vec<Button<'a>>,
    }

    impl<'a> Card<'a> {
        /// A locked card is shown greyed out and never opens.
        pub fn locked(&self) -> bool {
            self.style == "lock"
        }
        /// A page with a `%map` figure gets a first action that opens the map full screen.
        pub fn has_map(&self) -> bool {
            self.rows.iter().any(|r| r.starts_with("%map "))
        }
        /// Actions before the card's own buttons (the map opener).
        pub fn lead(&self) -> usize {
            usize::from(self.has_map())
        }
        pub fn action_count(&self) -> usize {
            self.lead() + self.buttons.len()
        }
        /// The card's own button behind an action index, if it is not the map opener.
        pub fn button_at(&self, action: usize) -> Option<&Button<'a>> {
            action.checked_sub(self.lead()).and_then(|i| self.buttons.get(i))
        }
        /// Selectable map spots: `%spot id|label|cell` rows, as (id, label, display cell).
        pub fn spots(&self) -> Vec<(&'a str, &'a str, usize)> {
            self.rows
                .iter()
                .filter_map(|r| r.strip_prefix("%spot "))
                .filter_map(|r| {
                    let mut f = r.splitn(3, '|');
                    let (id, label) = (f.next()?, f.next()?);
                    let cell = f.next()?.trim().parse().ok()?;
                    (!id.is_empty()).then_some((id, label, cell))
                })
                .collect()
        }
        /// Focus keys of the page's actions. Disabled actions stay focusable to show their reason.
        pub fn action_keys(&self) -> Vec<String> {
            let lead = self.has_map().then(|| "#map".to_string());
            lead.into_iter()
                .chain(
                    self.buttons
                        .iter()
                        .enumerate()
                        .map(|(i, b)| if b.id.is_empty() { format!("#disabled{i}") } else { b.id.to_string() }),
                )
                .collect()
        }
    }

    #[derive(Default, Debug)]
    pub struct Tab<'a> {
        pub name: &'a str,
        pub rows: Vec<&'a str>,
        pub entries: Vec<(&'a str, Vec<&'a str>)>,
        /// (action id, caption). An empty id is a disabled button.
        pub buttons: Vec<(&'a str, &'a str)>,
        pub cards: Vec<Card<'a>>,
    }

    impl Tab<'_> {
        /// Selectable entries (locked `~` rows are skipped).
        pub fn open_entries(&self) -> impl Iterator<Item = &(&str, Vec<&str>)> {
            self.entries.iter().filter(|e| e.0 != "~")
        }
        /// Keys of focusable items in display order: card keys, entry labels or button ids.
        pub fn focus_keys(&self) -> Vec<String> {
            if !self.cards.is_empty() {
                self.cards.iter().map(|c| c.key.to_string()).collect()
            } else if self.entries.is_empty() {
                self.buttons
                    .iter()
                    .enumerate()
                    .map(|(i, b)| if b.0.is_empty() { format!("#disabled{i}") } else { b.0.to_string() })
                    .collect()
            } else {
                self.open_entries().map(|e| e.0.split('|').next().unwrap_or("").to_string()).collect()
            }
        }
        /// Every action id the tab offers, bottom buttons and card actions alike.
        pub fn offers(&self, id: &str) -> bool {
            self.buttons.iter().any(|b| b.0 == id)
                || self.cards.iter().any(|c| c.buttons.iter().any(|b| b.id == id) || c.spots().iter().any(|s| s.0 == id))
        }
    }

    fn card(spec: &str) -> Option<Card<'_>> {
        let mut f = spec.splitn(4, '|');
        let (style, key, title) = (f.next()?, f.next()?, f.next()?);
        let badge = f.next().unwrap_or("");
        (!style.is_empty() && !key.is_empty() && !title.is_empty())
            .then(|| Card { style, key, title, badge, ..Card::default() })
    }

    /// Same line grammar as apps.rs::parse, plus cards.
    pub fn parse(body: &str) -> Vec<Tab<'_>> {
        let mut tabs: Vec<Tab> = Vec::new();
        for line in body.lines() {
            if let Some(name) = line.strip_prefix('@') {
                if tabs.len() == MAX_TABS {
                    break;
                }
                tabs.push(Tab { name, ..Tab::default() });
                continue;
            }
            if tabs.is_empty() {
                tabs.push(Tab::default())
            }
            let tab = tabs.last_mut().unwrap();
            if let Some(c) = line.strip_prefix('*').and_then(card) {
                tab.cards.push(c);
                continue;
            }
            if let Some(c) = tab.cards.last_mut() {
                if let Some(f) = line.strip_prefix(':') {
                    c.face.push(f)
                } else if let Some(b) = line.strip_prefix('!') {
                    let (instant, b) = b.strip_prefix('+').map_or((false, b), |r| (true, r));
                    match b.split_once('|') {
                        Some((id, label)) => c.buttons.push(Button { id, label, instant }),
                        None => c.rows.push(line),
                    }
                } else {
                    c.rows.push(line)
                }
                continue;
            }
            if let Some(label) = line.strip_prefix('>') {
                tab.entries.push((label, Vec::new()))
            } else if let Some(button) = line.strip_prefix('!').and_then(|v| v.split_once('|')) {
                tab.buttons.push(button)
            } else if let Some((_, rows)) = tab.entries.last_mut() {
                rows.push(line)
            } else {
                tab.rows.push(line)
            }
        }
        if tabs.is_empty() {
            tabs.push(Tab::default())
        }
        tabs
    }

    /// An action id the host may forward: 1–89 bytes of `[A-Za-z0-9 _.:-]`.
    /// No separators, newlines, pipes or path characters.
    pub fn valid_action(id: &str) -> bool {
        (1..90).contains(&id.len())
            && !id.starts_with(' ')
            && id.bytes().all(|b| b.is_ascii_alphanumeric() || b" _.:-".contains(&b))
    }
}

/// Controller and keyboard input, normalised.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Key {
    Left,
    Right,
    Up,
    Down,
    /// A or Enter.
    Accept,
    /// B or Escape.
    Back,
    /// X.
    Alt,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Input {
    pub key: Key,
    /// Auto-repeat from a held key. Accept and Alt ignore repeats so a held
    /// button cannot both select and confirm.
    pub repeat: bool,
}

impl Input {
    pub fn press(key: Key) -> Self {
        Input { key, repeat: false }
    }
    pub fn held(key: Key) -> Self {
        Input { key, repeat: true }
    }
}

/// Navigation with focus held by stable key rather than index.
pub mod nav {
    use super::view::{Card, Tab};
    use super::{Input, Key};
    use std::collections::HashMap;

    #[derive(Clone, Debug, Default, PartialEq, Eq)]
    pub struct Nav {
        pub tab: usize,
        pub item: usize,
        pub detail: bool,
        /// Focused action on an open card page.
        pub action: usize,
        /// Action id awaiting the second Accept.
        pub confirm: Option<String>,
        /// Full-screen map of the open card, with the selected spot.
        pub map: Option<usize>,
        /// Last focused key per tab name, restored on return to that tab.
        remembered: HashMap<String, String>,
    }

    #[derive(Debug, PartialEq, Eq)]
    pub enum Outcome {
        /// Input handled inside the app.
        Handled,
        /// Ignored (held key, nothing to do).
        Ignored,
        /// B at the top level. The host releases the phone.
        Close,
        /// Second Accept on an enabled button with an unchanged id.
        Request(String),
        /// A short notice for the player (locked card, disabled action).
        Note(String),
    }

    impl Nav {
        fn key_at(tab: &Tab, item: usize) -> Option<String> {
            tab.focus_keys().get(item).cloned()
        }
        fn remember(&mut self, tabs: &[Tab]) {
            if let Some(t) = tabs.get(self.tab)
                && let Some(k) = Self::key_at(t, self.item)
            {
                self.remembered.insert(t.name.to_string(), k);
            }
        }
        fn restore(&mut self, tabs: &[Tab]) {
            let t = &tabs[self.tab];
            let keys = t.focus_keys();
            self.item = self
                .remembered
                .get(t.name)
                .and_then(|k| keys.iter().position(|x| x == k))
                .unwrap_or(0);
        }

        /// Re-anchor after the view body changed (refresh, reorder, ticket replaced).
        /// Focus follows its key. A confirmation whose id disappeared is dropped,
        /// so a replaced ticket always needs a fresh pair of presses.
        pub fn reconcile(&mut self, tabs: &[Tab], previous_key: Option<&str>) {
            self.tab = self.tab.min(tabs.len() - 1);
            let t = &tabs[self.tab];
            let keys = t.focus_keys();
            if let Some(k) = previous_key
                && keys.get(self.item).map(String::as_str) != Some(k)
            {
                // Nearest match, so repeated labels never pull focus back to the first copy.
                let at = self.item;
                let near = |hit: &dyn Fn(&str) -> bool| {
                    keys.iter()
                        .enumerate()
                        .filter(|(_, x)| hit(x))
                        .min_by_key(|(i, _)| i.abs_diff(at))
                        .map(|(i, _)| i)
                };
                // A ticketed button id is `<ticket> <action>`. When a refresh replaces
                // the ticket, focus stays on the same action. Its confirmation still drops.
                let action = k.rsplit_once(' ').map(|(_, a)| a).filter(|_| t.entries.is_empty());
                if let Some(p) = near(&|x| x == k).or_else(|| {
                    action.and_then(|a| near(&|x| x.rsplit_once(' ').is_some_and(|(_, b)| b == a)))
                }) {
                    self.item = p;
                }
            }
            self.item = self.item.min(keys.len().saturating_sub(1));
            if !t.cards.is_empty() {
                if t.cards.get(self.item).is_none_or(|c| c.locked()) {
                    self.detail = false;
                }
                if !self.detail {
                    self.action = 0;
                    self.confirm = None;
                }
                match t.cards.get(self.item) {
                    Some(c) if self.detail && c.has_map() => {
                        let n = c.spots().len();
                        self.map = self.map.map(|s| s.min(n.saturating_sub(1)));
                    }
                    _ => self.map = None,
                }
                return;
            }
            if t.open_entries().next().is_none() {
                self.detail = false;
            }
            let current = t.buttons.get(self.item).map(|b| b.0);
            if self.confirm.is_some() && (self.confirm.as_deref() != current || !t.entries.is_empty()) {
                self.confirm = None;
            }
        }

        pub fn focused_key(&self, tabs: &[Tab]) -> Option<String> {
            tabs.get(self.tab).and_then(|t| Self::key_at(t, self.item))
        }

        /// The card whose page is open, if any.
        pub fn open_card<'b, 'a>(&self, tabs: &'b [Tab<'a>]) -> Option<&'b Card<'a>> {
            if !self.detail {
                return None;
            }
            tabs.get(self.tab).and_then(|t| t.cards.get(self.item))
        }

        /// Key of the focused action on an open card page.
        pub fn focused_action(&self, tabs: &[Tab]) -> Option<String> {
            self.open_card(tabs).and_then(|c| c.action_keys().get(self.action).cloned())
        }

        /// Re-anchor the focused action after a refresh. A ticketed id `<ticket> <action>` keeps
        /// focus on the same action when the ticket changes. The confirmation still drops.
        pub fn reconcile_action(&mut self, tabs: &[Tab], previous: Option<&str>) {
            let Some(c) = self.open_card(tabs) else { return };
            let keys = c.action_keys();
            if let Some(k) = previous
                && keys.get(self.action).map(String::as_str) != Some(k)
            {
                let at = self.action;
                let near = |hit: &dyn Fn(&str) -> bool| {
                    keys.iter()
                        .enumerate()
                        .filter(|(_, x)| hit(x))
                        .min_by_key(|(i, _)| i.abs_diff(at))
                        .map(|(i, _)| i)
                };
                let action = k.rsplit_once(' ').map(|(_, a)| a);
                if let Some(p) = near(&|x| x == k)
                    .or_else(|| action.and_then(|a| near(&|x| x.rsplit_once(' ').is_some_and(|(_, b)| b == a))))
                {
                    self.action = p;
                }
            }
            self.action = self.action.min(keys.len().saturating_sub(1));
            let current = c.button_at(self.action).map(|b| b.id);
            if self.confirm.is_some() && self.confirm.as_deref() != current {
                self.confirm = None;
            }
        }

        /// Input on a tab made of cards: the list, or one card's page with its own actions.
        fn apply_cards(&mut self, tabs: &[Tab], input: Input) -> Outcome {
            let t = &tabs[self.tab];
            let n = t.cards.len();
            if let (Some(sel), true) = (self.map, self.detail) {
                // Full-screen map: arrows pick a spot, A marks it on the game map, B goes back.
                let spots = t.cards[self.item].spots();
                let m = spots.len();
                match input.key {
                    Key::Up | Key::Left if m > 0 => self.map = Some((sel + m - 1) % m),
                    Key::Down | Key::Right if m > 0 => self.map = Some((sel + 1) % m),
                    Key::Accept => {
                        return match spots.get(sel) {
                            Some(s) => Outcome::Request(s.0.to_string()),
                            None => Outcome::Note("No spots to pick yet".into()),
                        };
                    }
                    Key::Back => self.map = None,
                    _ => return Outcome::Ignored,
                }
                return Outcome::Handled;
            }
            match input.key {
                Key::Left | Key::Right if self.detail => {
                    // Page through the other open cards of this tab.
                    let step = if input.key == Key::Left { n - 1 } else { 1 };
                    let mut i = self.item;
                    for _ in 1..n {
                        i = (i + step) % n;
                        if !t.cards[i].locked() {
                            self.item = i;
                            self.action = 0;
                            self.confirm = None;
                            self.map = None;
                            self.remember(tabs);
                            return Outcome::Handled;
                        }
                    }
                    return Outcome::Ignored;
                }
                Key::Left | Key::Right if tabs.len() > 1 => {
                    self.remember(tabs);
                    let m = tabs.len();
                    self.tab = (self.tab + if input.key == Key::Left { m - 1 } else { 1 }) % m;
                    self.detail = false;
                    self.action = 0;
                    self.confirm = None;
                    self.map = None;
                    self.restore(tabs);
                }
                Key::Up | Key::Down if self.detail => {
                    let m = t.cards[self.item].action_count();
                    if m == 0 {
                        return Outcome::Ignored;
                    }
                    self.action = (self.action + if input.key == Key::Up { m - 1 } else { 1 }) % m;
                    self.confirm = None;
                }
                Key::Up | Key::Down => {
                    self.item = (self.item + if input.key == Key::Up { n - 1 } else { 1 }) % n;
                    self.confirm = None;
                    self.remember(tabs);
                }
                Key::Accept if self.detail => {
                    let c = &t.cards[self.item];
                    if c.has_map() && self.action == 0 {
                        self.map = Some(0);
                        self.confirm = None;
                        return Outcome::Handled;
                    }
                    let Some(b) = c.button_at(self.action) else { return Outcome::Ignored };
                    if b.id.is_empty() {
                        let reason = b.label.split_once('|').map_or(b.label, |(_, r)| r);
                        return Outcome::Note(reason.to_string());
                    }
                    if b.instant || self.confirm.as_deref() == Some(b.id) {
                        self.confirm = None;
                        return Outcome::Request(b.id.to_string());
                    }
                    self.confirm = Some(b.id.to_string());
                }
                Key::Accept => {
                    let c = &t.cards[self.item];
                    if c.locked() {
                        return Outcome::Note(c.face.first().map_or("Locked", |f| f.split('|').next().unwrap_or("")).to_string());
                    }
                    self.remember(tabs);
                    self.detail = true;
                    self.action = 0;
                    self.confirm = None;
                }
                Key::Back if self.confirm.is_some() => self.confirm = None,
                Key::Back if self.detail => {
                    self.detail = false;
                    self.action = 0;
                    self.map = None;
                }
                Key::Back => {
                    self.remember(tabs);
                    self.confirm = None;
                    self.detail = false;
                    return Outcome::Close;
                }
                _ => return Outcome::Ignored,
            }
            Outcome::Handled
        }

        pub fn apply(&mut self, tabs: &[Tab], input: Input) -> Outcome {
            let anchor = self.focused_key(tabs);
            let action = self.focused_action(tabs);
            self.reconcile(tabs, anchor.as_deref());
            self.reconcile_action(tabs, action.as_deref());
            if input.repeat && matches!(input.key, Key::Accept | Key::Alt) {
                return Outcome::Ignored;
            }
            if !tabs[self.tab].cards.is_empty() {
                return self.apply_cards(tabs, input);
            }
            let t = &tabs[self.tab];
            let size = t.focus_keys().len();
            let has_entries = t.open_entries().next().is_some();
            match input.key {
                Key::Left | Key::Right if tabs.len() > 1 => {
                    self.remember(tabs);
                    let n = tabs.len();
                    self.tab = (self.tab + if input.key == Key::Left { n - 1 } else { 1 }) % n;
                    self.detail = false;
                    self.confirm = None;
                    self.restore(tabs);
                }
                Key::Up | Key::Down if size > 0 => {
                    self.item = (self.item + if input.key == Key::Up { size - 1 } else { 1 }) % size;
                    self.confirm = None;
                    self.remember(tabs);
                }
                // The trial Catalogue pairs one navigation action with each unlocked entry.
                // Keep purchases and other host actions on the confirmation path.
                Key::Accept if has_entries && self.detail && t.name == "Catalogue"
                    && t.buttons.len() == t.entries.len() && size == t.entries.len() => {
                    let id = t.buttons[self.item].0;
                    if id.split_once(' ').is_some_and(|(_, key)| key.starts_with("area_")) {
                        return Outcome::Request(id.to_owned());
                    }
                    return Outcome::Ignored;
                }
                Key::Accept if has_entries => {
                    self.remember(tabs);
                    self.detail = true;
                }
                Key::Accept if !t.buttons.is_empty() => {
                    let id = t.buttons[self.item].0;
                    if id.is_empty() {
                        return Outcome::Ignored;
                    }
                    if self.confirm.as_deref() == Some(id) {
                        self.confirm = None;
                        return Outcome::Request(id.to_string());
                    }
                    self.confirm = Some(id.to_string());
                }
                // Cancel keeps focus on the same button.
                Key::Back if self.confirm.is_some() => self.confirm = None,
                // Back from a detail stays on the entry shown (Up and Down in a
                // detail change entry, as in apps.rs).
                Key::Back if self.detail => self.detail = false,
                Key::Back => {
                    self.remember(tabs);
                    self.confirm = None;
                    self.detail = false;
                    return Outcome::Close;
                }
                _ => return Outcome::Ignored,
            }
            Outcome::Handled
        }
    }
}

/// Host: input capture, focus across open/close and action routing.
pub mod host {
    use super::nav::{Nav, Outcome};
    use super::registry::Registry;
    use super::view::{self, valid_action, Tab};
    use super::Input;

    #[derive(Debug, PartialEq, Eq)]
    pub enum Event {
        /// Not captured: the game and phone handle the input as normal.
        PassThrough,
        Handled,
        /// The app closed. Normal phone controls are back.
        Closed,
        /// Write `data` to `path` (relative to mods/scripts), then report with `written`.
        Write { path: String, data: String },
        /// A confirmed request the host refused to forward.
        Refused(Refusal),
    }

    #[derive(Debug, PartialEq, Eq)]
    pub enum Refusal {
        /// The app has no action capability (read-only).
        ReadOnly,
        /// The id failed `valid_action`.
        BadId,
        /// This exact id was already delivered; wait for the view to replace it.
        Replay,
        /// A previous write has not been reported yet.
        Busy,
    }

    #[derive(Debug, PartialEq, Eq)]
    pub struct Landing {
        pub tab: usize,
        pub item: usize,
        /// One-time banner, e.g. the invitation.
        pub banner: Option<String>,
    }

    #[derive(Default)]
    struct SlotState {
        nav: Nav,
        /// Delivered ids, each kept while the view still offers it.
        delivered: Vec<String>,
        in_flight: Option<String>,
        message: String,
    }

    pub struct Host {
        pub registry: Registry,
        open: Option<usize>,
        slots: Vec<SlotState>,
    }

    impl Host {
        pub fn new(registry: Registry) -> Self {
            let n = registry.tiles.len();
            Host { registry, open: None, slots: (0..n).map(|_| SlotState::default()).collect() }
        }

        pub fn captured(&self) -> Option<usize> {
            self.open
        }

        pub fn message(&self, slot: usize) -> &str {
            &self.slots[slot].message
        }

        pub fn nav(&self, slot: usize) -> &Nav {
            &self.slots[slot].nav
        }

        /// Host-specific navigation such as a sort key. Keep it to focus changes.
        pub fn nav_mut(&mut self, slot: usize) -> &mut Nav {
            &mut self.slots[slot].nav
        }

        /// Open a tile. Focus returns to the last tab and key of this session
        /// unless `highlight_home` (the invitation) asks for the first tab.
        /// A pending confirmation never survives a close.
        pub fn open(&mut self, slot: usize, body: &str, highlight_home: bool, banner: Option<String>) -> Landing {
            self.open_tabs(slot, &view::parse(body), highlight_home, banner)
        }

        /// As [`Host::open`], for a host that reorders or filters the parsed view
        /// before display. Focus keys then follow the displayed order.
        pub fn open_tabs(&mut self, slot: usize, tabs: &[Tab], highlight_home: bool, banner: Option<String>) -> Landing {
            self.open = Some(slot);
            let s = &mut self.slots[slot];
            s.message.clear();
            s.nav.confirm = None;
            s.nav.detail = false;
            if highlight_home {
                s.nav.tab = 0;
                s.nav.item = 0;
            }
            let anchor = s.nav.focused_key(tabs);
            s.nav.reconcile(tabs, anchor.as_deref());
            Landing { tab: s.nav.tab, item: s.nav.item, banner }
        }

        /// The game closed the phone or switched app without B. Input passes
        /// through again. Focus is kept; a pending confirmation is dropped on open.
        pub fn suspend(&mut self) {
            self.open = None;
        }

        /// The view body was re-read. Forget a delivered id once the view drops it.
        pub fn refresh(&mut self, slot: usize, body: &str, previous_body: &str) {
            self.refresh_tabs(slot, &view::parse(body), &view::parse(previous_body))
        }

        /// As [`Host::refresh`], with the displayed tabs before and after.
        pub fn refresh_tabs(&mut self, slot: usize, tabs: &[Tab], old: &[Tab]) {
            let s = &mut self.slots[slot];
            let anchor = s.nav.focused_key(old);
            let action = s.nav.focused_action(old);
            s.nav.reconcile(tabs, anchor.as_deref());
            s.nav.reconcile_action(tabs, action.as_deref());
            s.delivered.retain(|d| tabs.iter().any(|t| t.offers(d)));
        }

        pub fn input(&mut self, slot: usize, body: &str, input: Input) -> Event {
            self.input_tabs(slot, &view::parse(body), input)
        }

        /// As [`Host::input`], with the displayed tabs.
        pub fn input_tabs(&mut self, slot: usize, tabs: &[Tab], input: Input) -> Event {
            if self.open != Some(slot) {
                return Event::PassThrough;
            }
            let app = self.registry.tile(slot).expect("tile").clone();
            let s = &mut self.slots[slot];
            s.message.clear();
            match s.nav.apply(tabs, input) {
                Outcome::Handled | Outcome::Ignored => Event::Handled,
                Outcome::Note(m) => {
                    s.message = m;
                    Event::Handled
                }
                Outcome::Close => {
                    self.open = None;
                    Event::Closed
                }
                Outcome::Request(id) => {
                    let refusal = if !app.actions {
                        Some(Refusal::ReadOnly)
                    } else if !valid_action(&id) {
                        Some(Refusal::BadId)
                    } else if s.in_flight.is_some() {
                        Some(Refusal::Busy)
                    } else if s.delivered.contains(&id) {
                        Some(Refusal::Replay)
                    } else {
                        None
                    };
                    match refusal {
                        Some(r) => {
                            s.message = match r {
                                Refusal::ReadOnly => "Read-only app",
                                Refusal::BadId => "Invalid request",
                                Refusal::Replay => "Already sent",
                                Refusal::Busy => "Sending",
                            }
                            .into();
                            Event::Refused(r)
                        }
                        None => {
                            s.in_flight = Some(id.clone());
                            Event::Write { path: app.action_path(), data: id }
                        }
                    }
                }
            }
        }

        /// Report the outcome of a `Write`. A failed write can be retried.
        /// A report with no write pending is ignored.
        pub fn written(&mut self, slot: usize, ok: bool) {
            let s = &mut self.slots[slot];
            let Some(id) = s.in_flight.take() else { return };
            if ok && !s.delivered.contains(&id) {
                s.delivered.push(id);
            }
            s.message = if ok { "Request sent" } else { "Write failed" }.into();
        }
    }
}

/// One-time invitation, triggered by reading Off the Hook, with a first-catch
/// fallback. At most once: the state is persisted as Announced before the
/// banner is shown, so a crash loses the banner rather than repeating it.
pub mod invite {
    /// Record format version written by `encode`.
    pub const VERSION: u32 = 1;
    /// The magazine whose read triggers the invitation.
    pub const MAGAZINE: &str = "off_the_hook";
    /// Earlier session ids remembered to reject a replayed session start.
    pub const MAX_PAST: usize = 16;

    #[derive(Clone, Copy, Debug, PartialEq, Eq)]
    pub enum Reason {
        Magazine,
        FirstCatch,
    }

    #[derive(Clone, Copy, Debug, PartialEq, Eq)]
    pub enum State {
        /// New profile, not yet eligible.
        Unseen,
        /// Eligible, waiting for a safe moment.
        Pending(Reason),
        /// Banner shown (or about to be). First tab highlighted on next open.
        Announced(Reason),
        /// The player opened the app after the banner. Terminal.
        Opened(Reason),
        /// Existing profile from before invitations. Never announced. Terminal.
        Legacy,
        /// Unreadable record. Never announced, access unchanged. Terminal until repaired.
        Hold,
    }

    #[derive(Clone, Copy, Debug, PartialEq, Eq)]
    pub enum Source {
        Magazine,
        Fishing,
        Other,
    }

    #[derive(Clone, Copy, Debug, PartialEq, Eq)]
    pub enum Landing {
        /// Fish out of the water and recognised (verified detector event).
        Landed,
        Bite,
        Lost,
        /// Mission-required fish. Never counts.
        Mission,
    }

    #[derive(Clone, Debug, PartialEq, Eq)]
    pub enum Signal {
        /// A new game session (load or reload). Resets transient flags.
        Session,
        MagazineOpened(String),
        MagazineClosed,
        HotspotRevealed(Source),
        Landing(Landing),
        Mission(bool),
        Phone(bool),
    }

    /// How far each signal is backed by live evidence at a5ad581.
    #[derive(Clone, Copy, Debug, PartialEq, Eq)]
    pub enum Evidence {
        /// Observed in live reports on this project's ports.
        Verified,
        /// Plausible source exists, behaviour unobserved.
        Unverified,
        /// No known source.
        Missing,
    }

    pub fn evidence(signal: &Signal) -> Evidence {
        match signal {
            // Landing reports on LarpCity and VODKA; session identifies events, not saves.
            Signal::Session | Signal::Landing(Landing::Landed) => Evidence::Verified,
            // Bite and loss are distinguished offline (F01); mission fish need live checks.
            Signal::Landing(_) => Evidence::Unverified,
            // phone_screen::active_app is read every frame by apps.rs; not tested for this use.
            Signal::Phone(_) => Evidence::Unverified,
            // Mission label unavailable in free roam (state.md).
            Signal::Mission(_) => Evidence::Unverified,
            // No named magazine-read native in ViceHook 0.9 (integration.md).
            Signal::MagazineOpened(_) | Signal::MagazineClosed | Signal::HotspotRevealed(_) => Evidence::Missing,
        }
    }

    #[derive(Clone, Copy, Debug, PartialEq, Eq)]
    pub struct Envelope<'a> {
        pub session: u64,
        pub seq: u64,
        pub signal: &'a Signal,
    }

    #[derive(Debug, PartialEq, Eq)]
    pub enum Effect {
        None,
        /// Envelope dropped: stale session, repeated or old sequence.
        Replay,
        /// Persist `encode()` now, then show the banner.
        Announce(Reason),
    }

    #[derive(Debug)]
    pub struct Invitation {
        pub state: State,
        session: Option<u64>,
        /// Earlier sessions of this run. Session ids are not assumed to be ordered.
        past: Vec<u64>,
        last_seq: u64,
        magazine_open: bool,
        mission: bool,
        phone: bool,
        /// Off the Hook corroborated by a magazine-sourced hotspot reveal.
        pub corroborated: bool,
    }

    impl Invitation {
        /// Load from the persisted record. `None` means no record exists.
        /// `catches` is the owning app's lifetime landing count from its own ledger.
        pub fn load(record: Option<&str>, catches: u64) -> Self {
            let state = match record {
                None if catches > 0 => State::Legacy,
                None => State::Unseen,
                Some(r) => decode(r).unwrap_or(State::Hold),
            };
            Invitation {
                state,
                session: None,
                past: Vec::new(),
                last_seq: 0,
                magazine_open: false,
                mission: false,
                phone: false,
                corroborated: false,
            }
        }

        pub fn encode(&self) -> String {
            let (s, r) = match self.state {
                State::Unseen => ("unseen", None),
                State::Pending(r) => ("pending", Some(r)),
                State::Announced(r) => ("announced", Some(r)),
                State::Opened(r) => ("opened", Some(r)),
                State::Legacy => ("legacy", None),
                State::Hold => ("hold", None),
            };
            let r = match r {
                Some(Reason::Magazine) => "magazine",
                Some(Reason::FirstCatch) => "first_catch",
                None => "-",
            };
            format!("invite {VERSION} {s} {r}")
        }

        fn safe(&self) -> bool {
            !self.magazine_open && !self.mission && !self.phone
        }

        pub fn step(&mut self, env: Envelope) -> Effect {
            match (env.signal, self.session) {
                (Signal::Session, Some(s)) if env.session == s || self.past.contains(&env.session) => {
                    return Effect::Replay;
                }
                (Signal::Session, previous) => {
                    if let Some(p) = previous {
                        self.past.push(p);
                        if self.past.len() > MAX_PAST {
                            self.past.remove(0);
                        }
                    }
                    self.session = Some(env.session);
                    self.last_seq = env.seq;
                    self.magazine_open = false;
                    self.mission = false;
                    self.phone = false;
                }
                (_, Some(s)) if env.session == s && env.seq > self.last_seq => self.last_seq = env.seq,
                // No session yet, another session, or not newer.
                _ => return Effect::Replay,
            }
            match env.signal {
                Signal::MagazineOpened(title) => {
                    self.magazine_open = true;
                    if title == MAGAZINE && self.state == State::Unseen {
                        self.state = State::Pending(Reason::Magazine);
                    }
                }
                Signal::MagazineClosed => self.magazine_open = false,
                Signal::HotspotRevealed(Source::Magazine) => self.corroborated = true,
                Signal::HotspotRevealed(_) => {}
                Signal::Landing(Landing::Landed) if self.state == State::Unseen => {
                    self.state = State::Pending(Reason::FirstCatch)
                }
                Signal::Landing(_) => {}
                Signal::Mission(on) => self.mission = *on,
                Signal::Phone(on) => self.phone = *on,
                Signal::Session => {}
            }
            if let State::Pending(r) = self.state
                && self.safe()
            {
                self.state = State::Announced(r);
                return Effect::Announce(r);
            }
            Effect::None
        }

        /// The app opened. True once: highlight the first tab after the banner.
        pub fn opened(&mut self) -> bool {
            if let State::Announced(r) = self.state {
                self.state = State::Opened(r);
                return true;
            }
            false
        }
    }

    fn decode(record: &str) -> Option<State> {
        let mut f = record.trim_end().split(' ');
        if f.next()? != "invite" || f.next()? != "1" {
            return None;
        }
        let s = f.next()?;
        let r = match f.next()? {
            "magazine" => Some(Reason::Magazine),
            "first_catch" => Some(Reason::FirstCatch),
            "-" => None,
            _ => return None,
        };
        if f.next().is_some() {
            return None;
        }
        Some(match (s, r) {
            ("unseen", None) => State::Unseen,
            ("pending", Some(r)) => State::Pending(r),
            ("announced", Some(r)) => State::Announced(r),
            ("opened", Some(r)) => State::Opened(r),
            ("legacy", None) => State::Legacy,
            ("hold", None) => State::Hold,
            _ => return None,
        })
    }
}
