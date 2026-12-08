using System;
using System.IO;
using System.Management.Automation;
using System.Management.Automation.Runspaces;
using System.Reflection;
using System.Windows.Forms;

[assembly: AssemblyTitle("VICTORY-NVIDIA Launcher")]
[assembly: AssemblyDescription("Windows launcher for VIctory-NVIDIA releases")]
[assembly: AssemblyProduct("VICTORY-NVIDIA Launcher")]
[assembly: AssemblyVersion("1.1.0.0")]
[assembly: AssemblyFileVersion("1.1.0.0")]

internal static class Program
{
    [STAThread]
    private static int Main(string[] args)
    {
        bool check = args.Length == 1 && args[0] == "--check";
        try
        {
            using (Runspace runspace = RunspaceFactory.CreateRunspace())
            {
                runspace.ApartmentState = System.Threading.ApartmentState.STA;
                runspace.ThreadOptions = PSThreadOptions.UseCurrentThread;
                runspace.Open();
                Runspace previousRunspace = Runspace.DefaultRunspace;
                Runspace.DefaultRunspace = runspace;
                try
                {
                    using (PowerShell shell = PowerShell.Create())
                    using (Stream script = typeof(Program).Assembly.GetManifestResourceStream("Launcher.ps1"))
                    using (StreamReader reader = new StreamReader(script))
                    {
                        shell.Runspace = runspace;
                        shell.AddScript(reader.ReadToEnd())
                            .AddParameter("LauncherRoot", AppDomain.CurrentDomain.BaseDirectory);
                        if (check)
                            shell.AddParameter("Check", true);

                        foreach (PSObject result in shell.Invoke())
                            if (check)
                                Console.WriteLine(result);

                        if (shell.HadErrors)
                            throw new InvalidOperationException(shell.Streams.Error[0].ToString());
                    }
                }
                finally
                {
                    Runspace.DefaultRunspace = previousRunspace;
                }
            }
            return 0;
        }
        catch (Exception error)
        {
            if (check)
                Console.Error.WriteLine(error);
            else
                MessageBox.Show(error.Message, "VICTORY-NVIDIA Launcher", MessageBoxButtons.OK, MessageBoxIcon.Error);
            return 1;
        }
    }
}
