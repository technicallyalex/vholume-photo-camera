using System;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Reflection;
using System.Threading.Tasks;
using System.Windows.Forms;

[assembly: AssemblyTitle("VHOLUME Mod Installer")]
[assembly: AssemblyProduct("VHOLUME Photo Camera")]

internal sealed class Setup : Form
{
    private readonly TextBox folder = new TextBox();
    private readonly Button browse = new Button { Text = "&Browse..." };
    private readonly Button install = new Button { Text = "&Install Photo Camera" };
    private readonly Label status = new Label();
    private bool busy;
    private static string workspace;

    private static string Run(string arguments)
    {
        var info = new ProcessStartInfo {
            FileName = Path.Combine(Environment.SystemDirectory, @"WindowsPowerShell\v1.0\powershell.exe"),
            Arguments = "-NoProfile -NonInteractive -ExecutionPolicy Bypass -File \"" +
                Path.Combine(workspace, "Install-Photo-Camera.ps1") + "\" " + arguments,
            CreateNoWindow = true, UseShellExecute = false,
            RedirectStandardOutput = true, RedirectStandardError = true
        };
        info.EnvironmentVariables.Remove("PSModulePath");
        using (var process = Process.Start(info)) {
            var errors = process.StandardError.ReadToEndAsync();
            string output = process.StandardOutput.ReadToEnd();
            process.WaitForExit();
            if (process.ExitCode != 0) {
                string message = errors.Result.Trim();
                if (message.Length == 0) message = output.Trim();
                int end = message.IndexOf("\r\nAt ", StringComparison.Ordinal);
                throw new InvalidOperationException(end < 0 ? message : message.Substring(0, end));
            }
            return output.Trim();
        }
    }

    private static string Install(string path)
    {
        if (path.IndexOf('"') >= 0 || !Path.IsPathRooted(path)) {
            throw new ArgumentException("Choose the VHOLUME game folder.");
        }
        return Run("-GamePath \"" + Path.GetFullPath(path).TrimEnd('\\') + "\"");
    }

    private Setup(string path)
    {
        Text = "VHOLUME Mod Installer";
        Font = new Font("Segoe UI", 10);
        AutoScaleMode = AutoScaleMode.Font;
        StartPosition = FormStartPosition.CenterScreen;
        FormBorderStyle = FormBorderStyle.FixedDialog;
        MaximizeBox = false;
        ClientSize = new Size(530, 276);
        ShowIcon = false;
        var title = new Label {
            Text = "Photo Camera", Font = new Font(Font, FontStyle.Bold),
            Bounds = new Rectangle(22, 19, 486, 26)
        };
        var hint = new Label {
            Text = "Close VHOLUME before installing. Your camera settings will be kept.",
            Bounds = new Rectangle(22, 49, 486, 46)
        };
        var caption = new Label { Text = "Steam game &folder", Bounds = new Rectangle(22, 99, 486, 24) };
        folder.Bounds = new Rectangle(24, 125, 368, 28);
        folder.Text = path;
        browse.Bounds = new Rectangle(402, 122, 104, 32);
        status.Bounds = new Rectangle(22, 166, 484, 51);
        status.Text = path.Length == 0 ? "Select the VHOLUME folder from Steam." : "Ready to install Photo Camera.";
        status.AccessibleName = "Installation status";
        install.Bounds = new Rectangle(324, 222, 182, 36);
        install.Enabled = path.Length != 0;
        Controls.AddRange(new Control[] {title, hint, caption, folder, browse, status, install});
        AcceptButton = install;
        folder.TextChanged += delegate {
            install.Enabled = !busy && folder.Text.Trim().Length > 0;
            status.Text = install.Enabled ? "Ready to install Photo Camera." : "Select the VHOLUME folder from Steam.";
        };
        browse.Click += delegate {
            using (var picker = new FolderBrowserDialog {
                Description = "Select the VHOLUME game folder", ShowNewFolderButton = false,
                SelectedPath = folder.Text
            }) {
                if (picker.ShowDialog(this) == DialogResult.OK) folder.Text = picker.SelectedPath;
            }
        };
        install.Click += async delegate {
            if (install.Text == "&Close") { Close(); return; }
            busy = true;
            folder.Enabled = browse.Enabled = install.Enabled = false;
            status.Text = "Installing Photo Camera. Please wait...";
            string target = folder.Text.Trim();
            try {
                await Task.Run(() => Install(target));
                status.Text = "Installed. Enter a level and press 5 to equip the camera.";
                install.Text = "&Close";
                install.Enabled = true;
                install.Focus();
            } catch (Exception error) {
                status.Text = "Installation stopped. Resolve the issue and try again.";
                MessageBox.Show(this, error.Message, Text, MessageBoxButtons.OK, MessageBoxIcon.Warning);
                folder.Enabled = browse.Enabled = install.Enabled = true;
            } finally { busy = false; }
        };
        FormClosing += delegate(object sender, FormClosingEventArgs e) { e.Cancel = busy; };
    }

    [STAThread]
    private static int Main(string[] args)
    {
        Application.EnableVisualStyles();
        Application.SetCompatibleTextRenderingDefault(false);
        workspace = Path.Combine(Path.GetTempPath(), "VHOLUME-" + Guid.NewGuid().ToString("N"));
        try {
            Directory.CreateDirectory(workspace);
            var assembly = Assembly.GetExecutingAssembly();
            foreach (string name in assembly.GetManifestResourceNames()) {
                using (var data = assembly.GetManifestResourceStream(name))
                using (var file = File.Open(Path.Combine(workspace, name), FileMode.CreateNew))
                    data.CopyTo(file);
            }
            if (args.Length == 2 && args[0] == "--install") {
                Install(args[1]);
                return 0;
            }
            if (args.Length != 0) return 2;
            string detected = Run("-Detect");
            using (var window = new Setup(detected)) Application.Run(window);
            return 0;
        } catch (Exception error) {
            if (args.Length == 0) MessageBox.Show(error.Message, "VHOLUME Mod Installer");
            return 1;
        } finally {
            if (Directory.Exists(workspace)) Directory.Delete(workspace, true);
        }
    }
}
