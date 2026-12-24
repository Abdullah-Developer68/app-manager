//! Which applications are shown, and in what order. No drawing here.

use app_manager_core::{App, Source, leftovers::normal};
use std::cmp::Reverse;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Filter {
    All,
    From(Source),
    CommandLine,
    /// Those with a display scale of their own.
    Scaled,
    /// Those with a newer version.
    Updates,
}

impl Filter {
    pub fn title(self) -> &'static str {
        match self {
            Filter::All => "All apps",
            Filter::From(Source::Manual) => "Installed by hand",
            Filter::From(source) => source.label(),
            Filter::CommandLine => "Command line",
            Filter::Scaled => "Display scale",
            Filter::Updates => "Updates",
        }
    }

    pub fn holds(self, app: &App) -> bool {
        match self {
            Filter::All => true,
            Filter::From(source) => app.source == source,
            Filter::CommandLine => app.command_line,
            Filter::Scaled => app.scale.is_some(),
            Filter::Updates => app.update.is_some(),
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Column {
    Name,
    Source,
    Size,
    Changed,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Sort {
    pub column: Column,
    pub reversed: bool,
}

impl Sort {
    /// Clicking a column sorts by it, and clicking again turns it around. Sizes and dates start with the largest and the newest.
    pub fn click(self, column: Column) -> Self {
        Self { column, reversed: self.column == column && !self.reversed }
    }
}

/// The places in `apps` of those to show.
pub fn visible(apps: &[App], filter: Filter, query: &str, sort: Sort) -> Vec<usize> {
    let words: Vec<String> = query.split_whitespace().map(|w| w.to_lowercase()).collect();
    let mut found: Vec<(u8, usize)> =
        apps.iter().enumerate().filter(|(_, app)| filter.holds(app)).filter_map(|(i, app)| Some((rank(app, &words)?, i))).collect();
    // `apps` comes sorted by name, and these sorts keep that order among equals.
    match sort.column {
        Column::Name => {}
        Column::Source => found.sort_by_key(|(_, i)| apps[*i].source),
        Column::Size => found.sort_by_key(|(_, i)| Reverse(apps[*i].size)),
        Column::Changed => found.sort_by_key(|(_, i)| Reverse(apps[*i].changed)),
    }
    if sort.reversed {
        found.reverse();
    }
    if !words.is_empty() && sort.column == Column::Name {
        found.sort_by_key(|(rank, _)| *rank);
    }
    found.into_iter().map(|(_, i)| i).collect()
}

/// How well an application answers a search: 0 best, `None` not at all. Every word has to be somewhere.
fn rank(app: &App, words: &[String]) -> Option<u8> {
    let (name, id) = (app.name.to_lowercase(), app.identifier().to_lowercase());
    let summary = app.summary.to_lowercase();
    let mut worst = 0;
    for word in words {
        let plain = normal(word);
        worst = worst.max(if name.starts_with(word.as_str()) {
            0
        } else if name.contains(word.as_str()) || (plain.len() > 2 && normal(&name).contains(&plain)) {
            1
        } else if id.contains(word.as_str()) {
            2
        } else if summary.contains(word.as_str()) {
            3
        } else {
            return None;
        });
    }
    Some(worst)
}

/// `3 d ago`, and a plain date after a month.
pub fn when(then: Option<u64>, now: u64) -> String {
    let Some(then) = then else { return "Unknown".into() };
    let ago = now.saturating_sub(then);
    match ago {
        0..60 => "Just now".into(),
        60..3_600 => format!("{} min ago", ago / 60),
        3_600..86_400 => format!("{} h ago", ago / 3_600),
        86_400..2_592_000 => format!("{} d ago", ago / 86_400),
        _ => {
            // Howard Hinnant's civil-calendar formula.
            let z = (then / 86_400) as i64 + 719_468;
            let (era, doe) = (z / 146_097, z % 146_097);
            let yoe = (doe - doe / 1_460 + doe / 36_524 - doe / 146_096) / 365;
            let doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
            let mp = (5 * doy + 2) / 153;
            let (day, month) = (doy - (153 * mp + 2) / 5 + 1, if mp < 10 { mp + 3 } else { mp - 9 });
            let year = yoe + era * 400 + i64::from(month <= 2);
            const MONTHS: [&str; 12] = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];
            format!("{day} {} {year}", MONTHS[(month - 1) as usize])
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use app_manager_core::{
        Handle,
        scale::{Reach, Scale},
    };

    fn app(name: &str, package: &str, size: Option<u64>, summary: &str) -> App {
        App {
            key: package.into(),
            name: name.into(),
            summary: summary.into(),
            version: String::new(),
            source: Source::Debian,
            handle: Handle::Debian { package: package.into() },
            size,
            changed: None,
            icon: None,
            launchers: Vec::new(),
            programs: Vec::new(),
            tokens: Vec::new(),
            command_line: package == "gh",
            scalable: package != "gh",
            scale: (package == "cursor").then_some(Scale { percent: 100, reach: Reach::App }),
            update: None,
            locked: None,
            note: None,
        }
    }

    fn apps() -> Vec<App> {
        vec![
            app("Files", "nautilus", Some(10), "Browse your files"),
            app("gh", "gh", None, "GitHub from the terminal"),
            app("Grok Build", "cursor", Some(900), "Code editor"),
            app("OBS Studio", "obs-studio", Some(50), "Record files"),
        ]
    }

    const BY_NAME: Sort = Sort { column: Column::Name, reversed: false };

    fn names(filter: Filter, query: &str, sort: Sort) -> Vec<String> {
        let apps = apps();
        visible(&apps, filter, query, sort).into_iter().map(|i| apps[i].name.clone()).collect()
    }

    #[test]
    fn searching_looks_at_names_packages_and_summaries() {
        assert_eq!(names(Filter::All, "cursor", BY_NAME), ["Grok Build"]);
        assert_eq!(names(Filter::All, "files", BY_NAME), ["Files", "OBS Studio"], "names before summaries");
        assert_eq!(names(Filter::All, "obsstudio", BY_NAME), ["OBS Studio"]);
        assert_eq!(names(Filter::All, "code grok", BY_NAME), ["Grok Build"], "every word, anywhere");
        assert!(names(Filter::All, "code nothing", BY_NAME).is_empty());
        assert_eq!(names(Filter::CommandLine, "", BY_NAME), ["gh"]);
        assert_eq!(names(Filter::Scaled, "", BY_NAME), ["Grok Build"]);
    }

    #[test]
    fn sizes_start_large_and_unknown_ones_come_last() {
        let sort = BY_NAME.click(Column::Size);
        assert_eq!(names(Filter::All, "", sort), ["Grok Build", "OBS Studio", "Files", "gh"]);
        assert_eq!(names(Filter::All, "", sort.click(Column::Size))[0], "gh");
        assert_eq!(names(Filter::All, "", BY_NAME.click(Column::Name))[0], "OBS Studio");
    }

    #[test]
    fn dates_are_short() {
        let now = 1_800_000_000;
        assert_eq!(when(Some(now - 7_200), now), "2 h ago");
        assert_eq!(when(Some(now - 3 * 86_400), now), "3 d ago");
        assert_eq!(when(Some(1_709_164_800), now), "29 Feb 2024");
        assert_eq!(when(None, now), "Unknown");
    }
}
