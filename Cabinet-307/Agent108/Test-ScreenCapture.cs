using System;
using System.Drawing;
using System.Web.Script.Serialization;
using System.Reflection;
using System.Runtime.InteropServices;
class ScreenCaptureTests {
    [DllImport("kernel32.dll",CharSet=CharSet.Unicode,SetLastError=true)] static extern bool CreateHardLink(string link,string target,IntPtr security);
    static int checks;
    static void Check(bool value) {checks++;if(!value)throw new Exception("Screen capture check failed: "+checks);}
    static void Main() {
        Check(AgentScreenCapture.ValidId(new string('a',32)));
        Check(!AgentScreenCapture.ValidId("../image"));
        Check(!AgentScreenCapture.ValidId(new string('A',32)));
        Check(AgentScreenCapture.ScaledSize(5120,1440)==new Size(2560,720));
        Check(AgentScreenCapture.ScaledSize(1920,1080)==new Size(1920,1080));
        try{AgentScreenCapture.ScaledSize(32768,32768);throw new Exception("Must refuse excessive allocation");}catch(Exception e){Check(e.Message=="SCREEN_TOO_LARGE");}
        using(var image=new Bitmap(3840,2160)) {
            using(var g=Graphics.FromImage(image))g.Clear(Color.CornflowerBlue);
            byte[] data=AgentScreenCapture.Encode(image);
            Check(data.Length<AgentScreenCapture.MaxImageBytes);
            using(var stream=new System.IO.MemoryStream(data))using(var decoded=Image.FromStream(stream))Check(decoded.Size==new Size(2560,1440));
        }
        string temporary=System.IO.Path.Combine(System.IO.Path.GetTempPath(),"agent108-capture-test-"+Guid.NewGuid().ToString("N"));
        string link=temporary+"-link";
        try {
            System.IO.File.WriteAllBytes(temporary,new byte[]{1,2,3});
            var read=typeof(AgentScreenCapture).GetMethod("SafeRead",BindingFlags.NonPublic|BindingFlags.Static);
            Check(((byte[])read.Invoke(null,new object[]{temporary,10})).Length==3);
            try{read.Invoke(null,new object[]{temporary,1});throw new Exception("Must refuse oversized file");}catch(TargetInvocationException e){Check(e.InnerException.Message=="UNSAFE_CAPTURE_FILE");}
            Check(CreateHardLink(link,temporary,IntPtr.Zero));
            try{read.Invoke(null,new object[]{link,10});throw new Exception("Must refuse hard link");}catch(TargetInvocationException e){Check(e.InnerException.Message=="UNSAFE_CAPTURE_FILE");}
        } finally {if(System.IO.File.Exists(link))System.IO.File.Delete(link);if(System.IO.File.Exists(temporary))System.IO.File.Delete(temporary);}
        Console.WriteLine("PASS: "+checks+" capture checks; synthetic pixels only, no desktop captured.");
    }
}
