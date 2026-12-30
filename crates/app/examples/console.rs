use meter_app::Service;
use std::io::{self, BufRead};

fn main() -> io::Result<()> {
    let mut service = Service::default();
    for line in io::stdin().lock().lines() {
        println!("{}", service.dispatch(line?.as_bytes()));
    }
    Ok(())
}
