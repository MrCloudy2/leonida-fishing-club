//! Stand-in for the log macros the port modules use. Logging is not part of
//! the experiment, so every call compiles to nothing.
#[macro_export]
macro_rules! warn {
    ($($t:tt)*) => {};
}
#[macro_export]
macro_rules! debug {
    ($($t:tt)*) => {};
}
#[macro_export]
macro_rules! info {
    ($($t:tt)*) => {};
}
#[macro_export]
macro_rules! trace {
    ($($t:tt)*) => {};
}
#[macro_export]
macro_rules! error {
    ($($t:tt)*) => {};
}
