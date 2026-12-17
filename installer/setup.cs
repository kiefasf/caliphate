// Warstrategy's installer and updater (12 Dec 2026). One small program, built with the C# compiler that
// comes with every Windows (.NET Framework 4), with the whole game packed inside it.
// It always installs to the same folder, so a new version replaces the old one: one folder, one
// Start menu entry, one desktop shortcut. The game runs it with /update when you agree to update:
// it waits for the game to close, puts the new version in, and starts the game again.
using System;
using System.Diagnostics;
using System.IO;
using System.IO.Compression;
using System.Reflection;
using System.Threading;
using System.Windows.Forms;
using Microsoft.Win32;

static class Setup
{
    const string Name = "Warstrategy";
    const string OldName = "Caliphate";   // (the game's working title until 17 Dec 2026: its copy is removed)

    [STAThread]
    static int Main(string[] args)
    {
        bool update = Array.IndexOf(args, "/update") >= 0;
        string dir = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Programs", Name);
        // for checking the setup itself: /test=<folder> installs there only (no shortcuts, no entry in
        // Windows' list of apps, the game not started)
        bool test = false;
        foreach (string a in args) if (a.StartsWith("/test=")) { test = true; update = true; dir = a.Substring(6); }
        if (Array.IndexOf(args, "/uninstall") >= 0) return Uninstall(dir);
        string version = Assembly.GetExecutingAssembly().GetName().Version.ToString(2);
        try
        {
            if (!update)
            {
                var ok = MessageBox.Show("Install " + Name + " " + version + "?\n\nIt goes in:\n" + dir +
                    "\n\nAn older version there is replaced.", Name + " setup", MessageBoxButtons.OKCancel, MessageBoxIcon.Question);
                if (ok != DialogResult.OK) return 1;
            }
            // the game must be closed before its files can be replaced
            for (int i = 0; i < 60; i++)
            {
                if (Running() == 0) break;
                Thread.Sleep(500);
            }
            if (Running() > 0)
            {
                MessageBox.Show(Name + " is still running. Close it and run the setup again.", Name + " setup", MessageBoxButtons.OK, MessageBoxIcon.Warning);
                return 2;
            }
            // the old version's files go (your settings are kept elsewhere, by the game itself)
            if (Directory.Exists(dir))
                foreach (string f in Directory.GetFiles(dir)) File.Delete(f);
            Directory.CreateDirectory(dir);
            using (Stream s = Assembly.GetExecutingAssembly().GetManifestResourceStream("game.zip"))
            using (var zip = new ZipArchive(s, ZipArchiveMode.Read))
                foreach (ZipArchiveEntry e in zip.Entries)
                {
                    string to = Path.Combine(dir, e.FullName);
                    if (e.FullName.EndsWith("/")) { Directory.CreateDirectory(to); continue; }
                    Directory.CreateDirectory(Path.GetDirectoryName(to));
                    e.ExtractToFile(to, true);
                }
            string exe = Path.Combine(dir, Name + ".exe");
            if (test) return 0;
            // this program kept beside the game, to remove it again from Windows' list of apps
            string self = Assembly.GetExecutingAssembly().Location;
            string uninst = Path.Combine(dir, "uninstall.exe");
            if (!string.Equals(Path.GetFullPath(self), Path.GetFullPath(uninst), StringComparison.OrdinalIgnoreCase))
                File.Copy(self, uninst, true);
            Shortcut(Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Programs), Name + ".lnk"), exe, dir);
            Shortcut(Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory), Name + ".lnk"), exe, dir);
            using (RegistryKey k = Registry.CurrentUser.CreateSubKey(@"Software\Microsoft\Windows\CurrentVersion\Uninstall\" + Name))
            {
                k.SetValue("DisplayName", Name);
                k.SetValue("DisplayVersion", version);
                k.SetValue("Publisher", Name);
                k.SetValue("DisplayIcon", exe);
                k.SetValue("InstallLocation", dir);
                k.SetValue("UninstallString", "\"" + uninst + "\" /uninstall");
                k.SetValue("NoModify", 1);
                k.SetValue("NoRepair", 1);
            }
            RemoveOld();
            Process.Start(new ProcessStartInfo(exe) { WorkingDirectory = dir });
            return 0;
        }
        catch (Exception ex)
        {
            MessageBox.Show("The setup could not finish:\n" + ex.Message, Name + " setup", MessageBoxButtons.OK, MessageBoxIcon.Error);
            return 3;
        }
    }

    // the game running under its new name or its old one
    static int Running()
    {
        return Process.GetProcessesByName(Name).Length + Process.GetProcessesByName(OldName).Length;
    }

    // the copy installed under the old name: its folder, shortcuts and entry in Windows' list of apps
    // (the player's settings are not in it: the game copies them over itself)
    static void RemoveOld()
    {
        try
        {
            string old = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Programs", OldName);
            foreach (string lnk in new[] {
                Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Programs), OldName + ".lnk"),
                Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory), OldName + ".lnk") })
                if (File.Exists(lnk)) File.Delete(lnk);
            Registry.CurrentUser.DeleteSubKeyTree(@"Software\Microsoft\Windows\CurrentVersion\Uninstall\" + OldName, false);
            if (Directory.Exists(old) && File.Exists(Path.Combine(old, OldName + ".exe")))
                Directory.Delete(old, true);
        }
        catch (Exception) { }   // (whatever is left of it does no harm)
    }

    static int Uninstall(string dir)
    {
        if (MessageBox.Show("Remove " + Name + " from this computer?", Name, MessageBoxButtons.OKCancel, MessageBoxIcon.Question) != DialogResult.OK) return 1;
        foreach (string lnk in new[] {
            Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Programs), Name + ".lnk"),
            Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory), Name + ".lnk") })
            if (File.Exists(lnk)) File.Delete(lnk);
        Registry.CurrentUser.DeleteSubKeyTree(@"Software\Microsoft\Windows\CurrentVersion\Uninstall\" + Name, false);
        // this program is inside the folder: the folder goes a moment after it closes
        Process.Start(new ProcessStartInfo("cmd.exe", "/c ping -n 3 127.0.0.1 >nul & rmdir /s /q \"" + dir + "\"") { CreateNoWindow = true, UseShellExecute = false, WorkingDirectory = Path.GetTempPath() });
        return 0;
    }

    static void Shortcut(string lnk, string target, string dir)
    {
        Type t = Type.GetTypeFromProgID("WScript.Shell");
        dynamic shell = Activator.CreateInstance(t);
        dynamic sc = shell.CreateShortcut(lnk);
        sc.TargetPath = target;
        sc.WorkingDirectory = dir;
        sc.IconLocation = target + ",0";
        sc.Save();
    }
}
