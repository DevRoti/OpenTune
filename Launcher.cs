// OpenTune.exe - tiny launcher. The whole app is OpenTune.ps1, embedded as a resource so the exe is one file.
// It runs elevated (app.manifest), writes the script into an admin-only folder, and starts PowerShell on it.
using System;
using System.Diagnostics;
using System.IO;
using System.Reflection;
using System.Security.AccessControl;
using System.Security.Principal;
using System.Windows.Forms;

[assembly: AssemblyTitle("OpenTune")]
[assembly: AssemblyProduct("OpenTune")]
[assembly: AssemblyDescription("Open-source Windows gaming tune-up")]
[assembly: AssemblyCopyright("MIT License - OpenTune contributors")]
[assembly: AssemblyVersion("1.1.0.0")]
[assembly: AssemblyFileVersion("1.1.0.0")]

static class Launcher {
    static int Main(string[] args) {
        try {
            string root = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.CommonApplicationData), "OpenTuneApp");
            PrepareAdminOnlyFolder(root);
            foreach (string old in Directory.GetFiles(root, "*.ps1")) { try { File.Delete(old); } catch { } }   // in use by a running copy = fine

            string ps1 = Path.Combine(root, "OpenTune-" + Guid.NewGuid().ToString("N") + ".ps1");
            using (Stream s = Assembly.GetExecutingAssembly().GetManifestResourceStream("OpenTune.ps1"))
            using (FileStream f = File.Create(ps1)) { s.CopyTo(f); }

            string extra = "";
            foreach (string a in args) { if (a == "-Tray" || a == "-SelfTest") extra += " " + a; }   // only known switches

            ProcessStartInfo psi = new ProcessStartInfo("powershell.exe",
                "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File \"" + ps1 + "\"" + extra);
            psi.UseShellExecute = false;
            psi.CreateNoWindow = true;
            psi.EnvironmentVariables["OPENTUNE_EXE"] = Assembly.GetExecutingAssembly().Location;
            Process.Start(psi);
            return 0;
        } catch (Exception e) {
            MessageBox.Show("OpenTune could not start:\n\n" + e.Message, "OpenTune", MessageBoxButtons.OK, MessageBoxIcon.Error);
            return 1;
        }
    }

    // The script runs as admin, so the folder it lives in must not be writable by normal users -
    // otherwise another program could swap the script between writing and running it.
    static void PrepareAdminOnlyFolder(string dir) {
        SecurityIdentifier admins = new SecurityIdentifier(WellKnownSidType.BuiltinAdministratorsSid, null);
        SecurityIdentifier system = new SecurityIdentifier(WellKnownSidType.LocalSystemSid, null);
        SecurityIdentifier me = WindowsIdentity.GetCurrent().User;
        if (Directory.Exists(dir)) {
            IdentityReference owner = Directory.GetAccessControl(dir).GetOwner(typeof(SecurityIdentifier));
            if (!owner.Equals(admins) && !owner.Equals(system) && !owner.Equals(me)) Directory.Delete(dir, true);
        }
        DirectorySecurity sec = new DirectorySecurity();
        sec.SetAccessRuleProtection(true, false);
        foreach (SecurityIdentifier sid in new SecurityIdentifier[] { admins, system })
            sec.AddAccessRule(new FileSystemAccessRule(sid, FileSystemRights.FullControl,
                InheritanceFlags.ContainerInherit | InheritanceFlags.ObjectInherit, PropagationFlags.None, AccessControlType.Allow));
        if (Directory.Exists(dir)) Directory.SetAccessControl(dir, sec); else Directory.CreateDirectory(dir, sec);
    }
}
