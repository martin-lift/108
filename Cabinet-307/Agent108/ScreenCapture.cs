// One-shot console-session capture. No persistent log or notification UI.
using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.IO;
using System.Runtime.InteropServices;
using System.Security.AccessControl;
using System.Security.Principal;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Web.Script.Serialization;
using System.Windows.Forms;
using Microsoft.Win32.SafeHandles;

public static class AgentScreenCapture {
    public const int MaxImageBytes = 4 * 1024 * 1024;
    static readonly SecurityIdentifier Admins = new SecurityIdentifier(WellKnownSidType.BuiltinAdministratorsSid, null);
    static readonly SecurityIdentifier SystemSid = new SecurityIdentifier(WellKnownSidType.LocalSystemSid, null);
    static readonly string Root = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.CommonApplicationData), "Agent108ScreenCapture");
    static JavaScriptSerializer Json() { return new JavaScriptSerializer {MaxJsonLength=8*1024*1024, RecursionLimit=12}; }
    public static bool ValidId(string id) { return id != null && Regex.IsMatch(id, "\\A[a-f0-9]{32}\\z"); }
    static string RequestPath(string id) { if(!ValidId(id)) throw new Exception("INVALID_REQUEST"); return Path.Combine(Root,id); }
    static void PlainDirectory(string path) { if((File.GetAttributes(path)&FileAttributes.ReparsePoint)!=0) throw new Exception("UNSAFE_PATH"); }
    public static Size ScaledSize(int width,int height) {
        if(width<=0 || height<=0 || width>32768 || height>32768 || (long)width*height>100000000) throw new Exception("SCREEN_TOO_LARGE");
        double scale=Math.Min(1.0,2560.0/Math.Max(width,height));
        return new Size(Math.Max(1,(int)Math.Round(width*scale)),Math.Max(1,(int)Math.Round(height*scale)));
    }
    public static byte[] Encode(Bitmap original) {
        Size size=ScaledSize(original.Width,original.Height);
        using(var image=new Bitmap(size.Width,size.Height)) {
            using(var g=Graphics.FromImage(image)) {g.InterpolationMode=InterpolationMode.HighQualityBicubic;g.DrawImage(original,0,0,size.Width,size.Height);}
            ImageCodecInfo codec=null; foreach(var c in ImageCodecInfo.GetImageEncoders()) if(c.MimeType=="image/jpeg") codec=c;
            using(var parameters=new EncoderParameters(1)) using(var stream=new MemoryStream()) {
                parameters.Param[0]=new EncoderParameter(System.Drawing.Imaging.Encoder.Quality,75L);
                image.Save(stream,codec,parameters);
                if(stream.Length>MaxImageBytes) throw new Exception("IMAGE_TOO_LARGE");
                return stream.ToArray();
            }
        }
    }
    [DllImport("kernel32.dll")] static extern uint WTSGetActiveConsoleSessionId();
    [DllImport("wtsapi32.dll",CharSet=CharSet.Unicode,SetLastError=true)] static extern bool WTSQuerySessionInformationW(IntPtr server,uint session,int info,out IntPtr buffer,out uint bytes);
    [DllImport("wtsapi32.dll")] static extern void WTSFreeMemory(IntPtr buffer);
    static string SessionText(uint session,int field) {
        IntPtr p=IntPtr.Zero;uint count;
        try {if(!WTSQuerySessionInformationW(IntPtr.Zero,session,field,out p,out count)) throw new Exception("SESSION_UNAVAILABLE");return p==IntPtr.Zero?"":Marshal.PtrToStringUni(p);}
        finally {if(p!=IntPtr.Zero)WTSFreeMemory(p);}
    }
    static bool Active(uint session) {
        IntPtr p=IntPtr.Zero;uint count;
        try {return WTSQuerySessionInformationW(IntPtr.Zero,session,8,out p,out count)&&p!=IntPtr.Zero&&count>=4&&Marshal.ReadInt32(p)==0;}
        finally {if(p!=IntPtr.Zero)WTSFreeMemory(p);}
    }
    [DllImport("user32.dll",SetLastError=true)] static extern IntPtr OpenInputDesktop(uint flags,bool inherit,uint access);
    [DllImport("user32.dll",CharSet=CharSet.Unicode,SetLastError=true)] static extern bool GetUserObjectInformation(IntPtr handle,int index,StringBuilder buffer,uint size,out uint needed);
    [DllImport("user32.dll")] static extern bool CloseDesktop(IntPtr desktop);
    [DllImport("user32.dll")] static extern bool SetProcessDpiAwarenessContext(IntPtr context);
    static void RequireDesktop() {
        IntPtr desktop=OpenInputDesktop(0,false,1); // DESKTOP_READOBJECTS; never switch desktops.
        if(desktop==IntPtr.Zero) throw new Exception("SCREEN_LOCKED");
        try {uint needed;var name=new StringBuilder(256);if(!GetUserObjectInformation(desktop,2,name,512,out needed)||name.ToString()!="Default")throw new Exception("SCREEN_LOCKED");}
        finally {CloseDesktop(desktop);}
    }
    // Read without following a user-created junction/symlink, and reject hard links.
    [StructLayout(LayoutKind.Sequential)] struct FileInfo {
        public uint Attributes; public System.Runtime.InteropServices.ComTypes.FILETIME Created,Accessed,Written;
        public uint Volume,SizeHigh,SizeLow,Links,IndexHigh,IndexLow;
    }
    [DllImport("kernel32.dll",CharSet=CharSet.Unicode,SetLastError=true)] static extern SafeFileHandle CreateFile(string path,uint access,uint share,IntPtr security,uint disposition,uint flags,IntPtr template);
    [DllImport("kernel32.dll",SetLastError=true)] static extern bool GetFileInformationByHandle(SafeFileHandle handle,out FileInfo info);
    static byte[] SafeRead(string path,int maximum) {
        using(var handle=CreateFile(path,0x80000000,0,IntPtr.Zero,3,0x00200000,IntPtr.Zero)) {
            if(handle.IsInvalid) throw new Exception("CAPTURE_READ_FAILED");
            FileInfo info;
            if(!GetFileInformationByHandle(handle,out info)||(info.Attributes&0x410)!=0||info.Links!=1||info.SizeHigh!=0||info.SizeLow>maximum)throw new Exception("UNSAFE_CAPTURE_FILE");
            using(var stream=new FileStream(handle,FileAccess.Read)) {
                byte[] bytes=new byte[info.SizeLow];int offset=0;
                while(offset<bytes.Length){int read=stream.Read(bytes,offset,bytes.Length-offset);if(read<=0)throw new Exception("CAPTURE_READ_FAILED");offset+=read;}
                return bytes;
            }
        }
    }
    static void SecureRoot() {
        if(Directory.Exists(Root)) {
            PlainDirectory(Root);
            var owner=Directory.GetAccessControl(Root).GetOwner(typeof(SecurityIdentifier));
            if(!owner.Equals(Admins)&&!owner.Equals(SystemSid))throw new Exception("UNTRUSTED_CAPTURE_ROOT");
        }
        var acl=new DirectorySecurity();acl.SetAccessRuleProtection(true,false);acl.SetOwner(Admins);
        foreach(var sid in new[]{Admins,SystemSid})acl.AddAccessRule(new FileSystemAccessRule(sid,FileSystemRights.FullControl,InheritanceFlags.ContainerInherit|InheritanceFlags.ObjectInherit,PropagationFlags.None,AccessControlType.Allow));
        acl.AddAccessRule(new FileSystemAccessRule(new SecurityIdentifier(WellKnownSidType.BuiltinUsersSid,null),FileSystemRights.ReadAndExecute,AccessControlType.Allow));
        Directory.CreateDirectory(Root,acl);Directory.SetAccessControl(Root,acl);
    }
    static void DeleteRequest(string directory) {
        if(!Directory.Exists(directory))return;
        if(Path.GetDirectoryName(directory)!=Root||!ValidId(Path.GetFileName(directory)))throw new Exception("UNSAFE_CLEANUP_PATH");
        PlainDirectory(directory);
        foreach(string entry in Directory.GetFileSystemEntries(directory)) {
            if((File.GetAttributes(entry)&FileAttributes.Directory)!=0) Directory.Delete(entry,false);
            else File.Delete(entry);
        }
        Directory.Delete(directory,false);
    }
    static Dictionary<string,object> Failure(string code,string id) {
        return new Dictionary<string,object>{{"status","failed"},{"code",code},{"request_id",id},{"computer",Environment.MachineName}};
    }
    public static void CleanupStale() {
        if(!Directory.Exists(Root)||!new WindowsPrincipal(WindowsIdentity.GetCurrent()).IsInRole(WindowsBuiltInRole.Administrator))return;
        Mutex gate=null;bool owns=false;
        try {
            gate=new Mutex(false,"Global\\Agent108.ScreenCapture");try{owns=gate.WaitOne(0);}catch(AbandonedMutexException){owns=true;}
            if(!owns)return;
            SecureRoot();
            foreach(string old in Directory.GetDirectories(Root)) {
                string id=Path.GetFileName(old);
                if(!ValidId(id)||Directory.GetLastWriteTimeUtc(old)>=DateTime.UtcNow.AddMinutes(-10))continue;
                try {
                    dynamic scheduler=Activator.CreateInstance(Type.GetTypeFromProgID("Schedule.Service"));scheduler.Connect();dynamic folder=scheduler.GetFolder("\\");
                    dynamic task=null;try{task=folder.GetTask("Agent108-Screen-"+id);}catch(COMException){}
                    if(task!=null) {
                        dynamic definition=task.Definition;
                        if((string)definition.RegistrationInfo.Description!="Agent108 one-shot screen capture"||(int)definition.Actions.Count!=1||
                           !String.Equals((string)definition.Actions.Item(1).Path,Process.GetCurrentProcess().MainModule.FileName,StringComparison.OrdinalIgnoreCase)||
                           (string)definition.Actions.Item(1).Arguments!="capture-worker "+id)continue;
                        if((int)task.State==4||(int)task.State==2){task.Stop(0);Thread.Sleep(200);}
                        folder.DeleteTask("Agent108-Screen-"+id,0);
                    }
                    DeleteRequest(old);
                } catch{}
            }
        } catch{} finally {if(owns)gate.ReleaseMutex();if(gate!=null)gate.Dispose();}
    }
    public static int Worker(string id) {
        string directory=RequestPath(id);Dictionary<string,object> result;
        try {
            PlainDirectory(Root);PlainDirectory(directory);
            uint session=WTSGetActiveConsoleSessionId();
            if(session==UInt32.MaxValue||session==0||Process.GetCurrentProcess().SessionId!=(int)session||!Active(session))throw new Exception("SESSION_CHANGED");
            RequireDesktop();
            SetProcessDpiAwarenessContext(new IntPtr(-4)); // Per-monitor aware: physical pixels across displays.
            var bounds=SystemInformation.VirtualScreen;ScaledSize(bounds.Width,bounds.Height);
            byte[] data;
            using(var bitmap=new Bitmap(bounds.Width,bounds.Height)) {
                using(var graphics=Graphics.FromImage(bitmap))graphics.CopyFromScreen(bounds.Left,bounds.Top,0,0,bounds.Size,CopyPixelOperation.SourceCopy);
                RequireDesktop();
                if(WTSGetActiveConsoleSessionId()!=session||!Active(session))throw new Exception("SESSION_CHANGED");
                data=Encode(bitmap);
            }
            using(var image=new FileStream(Path.Combine(directory,"screen.jpg"),FileMode.CreateNew,FileAccess.Write,FileShare.None))image.Write(data,0,data.Length);
            result=new Dictionary<string,object>{{"status","captured"},{"code",""},{"request_id",id},{"computer",Environment.MachineName},{"session_id",(int)session},{"captured_at",DateTime.UtcNow.ToString("o")},{"image_bytes",data.Length}};
        } catch(Exception error) {result=Failure(Regex.IsMatch(error.Message,"\\A[A-Z_]+\\z")?error.Message:"CAPTURE_FAILED",id);}
        try {using(var output=new FileStream(Path.Combine(directory,"result.json"),FileMode.CreateNew,FileAccess.Write,FileShare.None))using(var writer=new StreamWriter(output,new UTF8Encoding(false)))writer.Write(Json().Serialize(result));return 0;} catch{return 1;}
    }
    public static int Capture(string id) {
        Dictionary<string,object> result=Failure("CAPTURE_FAILED",id);
        Mutex gate=null;bool owns=false;string directory=null;dynamic folder=null;string taskName=null;bool taskCreated=false;
        try {
            if(!ValidId(id))throw new Exception("INVALID_REQUEST");
            if(!new WindowsPrincipal(WindowsIdentity.GetCurrent()).IsInRole(WindowsBuiltInRole.Administrator))throw new Exception("ADMIN_REQUIRED");
            gate=new Mutex(false,"Global\\Agent108.ScreenCapture");
            try {owns=gate.WaitOne(0);}catch(AbandonedMutexException){owns=true;}
            if(!owns)throw new Exception("CAPTURE_BUSY");
            SecureRoot();
            uint session=WTSGetActiveConsoleSessionId();
            if(session==UInt32.MaxValue||session==0||!Active(session))throw new Exception("NO_USER");
            string user=SessionText(session,5),domain=SessionText(session,7);
            if(String.IsNullOrWhiteSpace(user))throw new Exception("NO_USER");
            var sid=(SecurityIdentifier)new NTAccount(domain,user).Translate(typeof(SecurityIdentifier));
            string candidate=RequestPath(id);if(Directory.Exists(candidate))throw new Exception("REQUEST_EXISTS");
            var acl=new DirectorySecurity();acl.SetAccessRuleProtection(true,false);acl.SetOwner(Admins);
            foreach(var owner in new[]{Admins,SystemSid,sid})acl.AddAccessRule(new FileSystemAccessRule(owner,owner.Equals(sid)?FileSystemRights.Modify:FileSystemRights.FullControl,InheritanceFlags.ContainerInherit|InheritanceFlags.ObjectInherit,PropagationFlags.None,AccessControlType.Allow));
            Directory.CreateDirectory(candidate,acl);directory=candidate;
            dynamic scheduler=Activator.CreateInstance(Type.GetTypeFromProgID("Schedule.Service"));scheduler.Connect();folder=scheduler.GetFolder("\\");
            dynamic definition=scheduler.NewTask(0);
            definition.RegistrationInfo.Description="Agent108 one-shot screen capture";
            definition.Principal.UserId=sid.Value;definition.Principal.LogonType=3;definition.Principal.RunLevel=0;
            definition.Settings.Enabled=true;definition.Settings.AllowDemandStart=true;definition.Settings.Hidden=true;
            definition.Settings.DisallowStartIfOnBatteries=false;definition.Settings.StopIfGoingOnBatteries=false;definition.Settings.ExecutionTimeLimit="PT30S";
            dynamic action=definition.Actions.Create(0);action.Path=Process.GetCurrentProcess().MainModule.FileName;action.Arguments="capture-worker "+id;
            taskName="Agent108-Screen-"+id;
            dynamic task=folder.RegisterTaskDefinition(taskName,definition,2,sid.Value,null,3,"D:P(A;;GA;;;SY)(A;;GA;;;BA)");taskCreated=true;
            if(WTSGetActiveConsoleSessionId()!=session||SessionText(session,5)!=user||SessionText(session,7)!=domain)throw new Exception("SESSION_CHANGED");
            task.RunEx(null,4,(int)session,null);
            var timer=Stopwatch.StartNew();
            while(timer.Elapsed.TotalSeconds<35) {
                if(File.Exists(Path.Combine(directory,"result.json"))&&(int)task.State!=4&&(int)task.State!=2)break;
                Thread.Sleep(100);
            }
            if(!File.Exists(Path.Combine(directory,"result.json")))throw new Exception("CAPTURE_TIMEOUT");
            result=Json().Deserialize<Dictionary<string,object>>(Encoding.UTF8.GetString(SafeRead(Path.Combine(directory,"result.json"),16384)));
            if((string)result["request_id"]!=id||(string)result["computer"]!=Environment.MachineName)throw new Exception("INVALID_CAPTURE_RESULT");
            if((string)result["status"]=="captured") {
                if(Convert.ToInt32(result["session_id"])!=(int)session||WTSGetActiveConsoleSessionId()!=session||!Active(session)||SessionText(session,5)!=user||SessionText(session,7)!=domain)throw new Exception("SESSION_CHANGED");
                byte[] data=SafeRead(Path.Combine(directory,"screen.jpg"),MaxImageBytes);
                if(data.Length<4||data[0]!=255||data[1]!=216||data.Length!=Convert.ToInt32(result["image_bytes"]))throw new Exception("INVALID_IMAGE");
                result["image_base64"]=Convert.ToBase64String(data);
            }
        } catch(Exception error) {result=Failure(Regex.IsMatch(error.Message,"\\A[A-Z_]+\\z")?error.Message:"CAPTURE_FAILED",id);}
        finally {
            bool clean=true;
            if(taskCreated)try{dynamic task=folder.GetTask(taskName);if((int)task.State==4||(int)task.State==2){task.Stop(0);Thread.Sleep(200);}folder.DeleteTask(taskName,0);}catch{clean=false;}
            if(directory!=null)try{DeleteRequest(directory);}catch{clean=false;}
            if(!clean)result=Failure("CLEANUP_FAILED",id);
            if(owns)gate.ReleaseMutex();if(gate!=null)gate.Dispose();
        }
        Console.WriteLine(Json().Serialize(result));
        return 0;
    }
}
