//! Prints what the page Updates would show. Changes nothing.

use app_manager_core::{env::Env, human_size, scan, update};

fn main() {
    let env = Env::system();
    let mut found = update::Found::new();
    for source in update::SOURCES {
        let start = std::time::Instant::now();
        let checked = update::check(source, &env);
        println!("{} in {:.0?}: {} newer, held {:?}, {:?}", source.label(), start.elapsed(), checked.offers.len(), checked.held, checked.problem);
        found.insert(source, checked);
    }
    let mut apps = scan::scan(&env);
    update::mark(&mut apps, &found);
    for app in &apps {
        let offer = app.update.as_ref().map(|o| format!("{} => {} ({})", o.old, o.new, o.download.map(human_size).unwrap_or_default()));
        println!("{:<9} {:<34} {}", app.source.label(), app.name, offer.unwrap_or_else(|| format!("{:?}", update::standing(app, &found))));
    }
    for part in update::parts(&apps, &found) {
        println!("part      {:<9} {:<50} {} => {} {}", part.source.label(), part.name, part.old, part.new, part.download.map(human_size).unwrap_or_default());
    }
}
