#![windows_subsystem = "console"]

use std::env;
use std::fs;
use std::io::{self, Write};
use std::path::{Path, PathBuf};
use std::process::{Command, ExitCode};
use std::time::{SystemTime, UNIX_EPOCH};

const EMBEDDED_INSTALL_SCRIPT: &str = include_str!("../../install.ps1");

fn main() -> ExitCode {
    let args: Vec<String> = env::args().skip(1).collect();
    let pause_at_end = args.is_empty();

    let executable = match env::current_exe() {
        Ok(path) => path,
        Err(error) => {
            eprintln!();
            eprintln!("Kilo Launcher setup failed: {error}");
            pause(pause_at_end);
            return ExitCode::FAILURE;
        }
    };

    let executable_dir = executable
        .parent()
        .map(Path::to_path_buf)
        .unwrap_or_else(|| PathBuf::from("."));

    let local_script = executable_dir.join("install.ps1");
    let (script_path, temp_script) = if local_script.is_file() {
        (local_script, None)
    } else {
        match write_embedded_script() {
            Ok(path) => {
                let temp = path.clone();
                (path, Some(temp))
            }
            Err(error) => {
                eprintln!();
                eprintln!("Kilo Launcher setup failed: {error}");
                pause(pause_at_end);
                return ExitCode::FAILURE;
            }
        }
    };

    let pwsh = match find_executable("pwsh.exe") {
        Some(path) => path,
        None => {
            if !install_powershell() {
                cleanup(temp_script.as_deref());
                pause(pause_at_end);
                return ExitCode::FAILURE;
            }

            match find_executable("pwsh.exe") {
                Some(path) => path,
                None => {
                    eprintln!("PowerShell 7 was installed but pwsh.exe could not be found. Restart your terminal and run setup again.");
                    cleanup(temp_script.as_deref());
                    pause(pause_at_end);
                    return ExitCode::FAILURE;
                }
            }
        }
    };

    let mut command = Command::new(&pwsh);
    command
        .arg("-NoLogo")
        .arg("-NoProfile")
        .arg("-ExecutionPolicy")
        .arg("Bypass")
        .arg("-File")
        .arg(&script_path);
    for arg in &args {
        command.arg(arg);
    }
    command.current_dir(&executable_dir);

    let result = command.status();
    cleanup(temp_script.as_deref());

    let exit_code = match result {
        Ok(status) => status.code().unwrap_or(1),
        Err(error) => {
            eprintln!();
            eprintln!("Kilo Launcher setup failed: could not start PowerShell - {error}");
            1
        }
    };

    pause(pause_at_end);

    if exit_code == 0 {
        ExitCode::SUCCESS
    } else {
        ExitCode::from(exit_code as u8)
    }
}

fn write_embedded_script() -> io::Result<PathBuf> {
    let stamp = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|duration| duration.as_nanos())
        .unwrap_or(0);

    let path = env::temp_dir().join(format!(
        "KiloLauncher-install-{}-{stamp}.ps1",
        std::process::id()
    ));
    fs::write(&path, EMBEDDED_INSTALL_SCRIPT.as_bytes())?;
    Ok(path)
}

fn cleanup(path: Option<&Path>) {
    if let Some(path) = path {
        let _ = fs::remove_file(path);
    }
}

fn find_executable(name: &str) -> Option<PathBuf> {
    if let Some(path_var) = env::var_os("PATH") {
        for dir in env::split_paths(&path_var) {
            let candidate = dir.join(name);
            if candidate.is_file() {
                return Some(candidate);
            }
        }
    }

    if name.eq_ignore_ascii_case("pwsh.exe") {
        let mut known = Vec::new();
        if let Some(program_files) = env::var_os("ProgramFiles") {
            let root = PathBuf::from(program_files);
            known.push(root.join(r"PowerShell\7\pwsh.exe"));
            known.push(root.join(r"PowerShell\7-preview\pwsh.exe"));
        }
        if let Some(local_app_data) = env::var_os("LOCALAPPDATA") {
            known.push(PathBuf::from(local_app_data).join(r"Microsoft\WindowsApps\pwsh.exe"));
        }
        for candidate in known {
            if candidate.is_file() {
                return Some(candidate);
            }
        }
    }

    None
}

fn install_powershell() -> bool {
    println!();
    println!("Kilo Launcher requires PowerShell 7, which was not found.");

    let winget = find_executable("winget.exe").or_else(|| {
        env::var_os("LOCALAPPDATA")
            .map(|root| PathBuf::from(root).join(r"Microsoft\WindowsApps\winget.exe"))
            .filter(|path| path.is_file())
    });

    let winget = match winget {
        Some(path) => path,
        None => {
            println!("Install PowerShell 7 from https://github.com/PowerShell/PowerShell/releases and run setup again.");
            return false;
        }
    };

    print!("Install PowerShell 7 now with winget? [Y/n] ");
    let _ = io::stdout().flush();

    let mut answer = String::new();
    if io::stdin().read_line(&mut answer).is_err() {
        return false;
    }
    let answer = answer.trim();
    if answer.starts_with('n') || answer.starts_with('N') {
        return false;
    }

    println!();
    let result = Command::new(&winget)
        .args([
            "install",
            "--id",
            "Microsoft.PowerShell",
            "--source",
            "winget",
            "--accept-package-agreements",
            "--accept-source-agreements",
        ])
        .status();

    if let Err(error) = result {
        eprintln!("Could not run winget: {error}");
        return false;
    }

    find_executable("pwsh.exe").is_some()
}

fn pause(enabled: bool) {
    if !enabled {
        return;
    }

    println!();
    let _ = Command::new("cmd").args(["/C", "pause"]).status();
}
