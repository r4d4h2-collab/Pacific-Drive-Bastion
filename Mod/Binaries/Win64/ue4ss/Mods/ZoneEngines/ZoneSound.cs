using System;
using System.IO;
using System.Threading;
using System.Diagnostics;
using System.Runtime.InteropServices;
public static class ZoneSound {
 [StructLayout(LayoutKind.Sequential, Pack=2)] struct Format {public ushort tag,channels; public int rate,bytes;public ushort align,bits,extra;}
 [StructLayout(LayoutKind.Sequential)] struct Header {public IntPtr data;public int length,used; public IntPtr user;public int flags,loops;public IntPtr next,reserved;}
 [DllImport("winmm.dll")] static extern int waveOutOpen(out IntPtr h,int device,ref Format f,IntPtr cb,IntPtr inst,int flags);
 [DllImport("winmm.dll")] static extern int waveOutPrepareHeader(IntPtr h,IntPtr b,int size);
 [DllImport("winmm.dll")] static extern int waveOutWrite(IntPtr h,IntPtr b,int size);
 [DllImport("winmm.dll")] static extern int waveOutUnprepareHeader(IntPtr h,IntPtr b,int size);
 [DllImport("winmm.dll")] static extern int waveOutReset(IntPtr h);
 [DllImport("winmm.dll")] static extern int waveOutClose(IntPtr h);
 [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
 [DllImport("user32.dll")] static extern int GetWindowThreadProcessId(IntPtr w,out int pid);
 static short[][] clips=new short[5][];
 static double pos=0,vol=0,rate=1;
 static int mode=0;
 static void Mix(short[] a,int target,double gas,double v){
  double speed=.79+.35*v+.26*gas;
  for(int j=0;j<a.Length;j++){
   if(mode!=target && vol<.001){mode=target;pos=0;}
   double level=mode==0||mode!=target?0:.24+.21*gas+.08*v;
   vol+=(level-vol)*.0025;rate+=(speed-rate)*.0004;
   if(mode==0){a[j]=0;continue;}
   short[] x=clips[mode];int n=(int)pos;
   a[j]=(short)(vol*(x[n]+(pos-n)*(x[(n+1)%x.Length]-x[n])));
   pos=(pos+rate)%x.Length;
  }
 }
 public static void Run(string root,bool test){
  for(int i=1;i<=4;i++){
   byte[] wav=File.ReadAllBytes(Path.Combine(root,"Audio",i+".wav"));
   int p=12;while(p+8<wav.Length && BitConverter.ToInt32(wav,p)!=0x61746164)p+=8+BitConverter.ToInt32(wav,p+4);
   int size=BitConverter.ToInt32(wav,p+4);
   if(size<48000||BitConverter.ToInt32(wav,24)!=24000||BitConverter.ToInt16(wav,22)!=1)throw new Exception("Invalid WAV");
   clips[i]=new short[size/2];Buffer.BlockCopy(wav,p+8,clips[i],0,size);
  }
  short[] samples=new short[960];
  if(test){for(int i=1;i<=4;i++){for(int k=0;k<200;k++)Mix(samples,i,1,.5);if(mode!=i||Array.TrueForAll(samples,x=>x==0))throw new Exception("Silent");}return;}
  bool fresh;using(Mutex m=new Mutex(true,"Local\\ZoneEngines04",out fresh)){
   if(!fresh)return;
   Format fmt=new Format{tag=1,channels=1,rate=24000,bytes=48000,align=2,bits=16};
   IntPtr h;if(waveOutOpen(out h,-1,ref fmt,IntPtr.Zero,IntPtr.Zero,0)!=0)throw new Exception("Audio device unavailable");
   int len=Marshal.SizeOf(typeof(Header));IntPtr[] hdr=new IntPtr[3],buf=new IntPtr[3];
   string path=Path.Combine(root,"motor.state");bool seen=false;DateTime until=DateTime.UtcNow.AddMinutes(6);
   try{
    for(int i=0;i<3;i++){
     buf[i]=Marshal.AllocHGlobal(1920);hdr[i]=Marshal.AllocHGlobal(len);
     Marshal.StructureToPtr(new Header{data=buf[i],length=1920},hdr[i],false);
     if(waveOutPrepareHeader(h,hdr[i],len)!=0)throw new Exception("Audio buffer unavailable");
    }
    int q=0,id=0,g=0,v=0;bool active=false;
    while(true){
     int i=q%3;
     if(q>=3 && (Marshal.ReadInt32(hdr[i],(int)Marshal.OffsetOf(typeof(Header),"flags"))&1)==0){Thread.Sleep(6);continue;}
     if(i==0){
      int pid;GetWindowThreadProcessId(GetForegroundWindow(),out pid);active=false;bool running=false;
      foreach(Process p in Process.GetProcessesByName("PenDriverPro-Win64-Shipping")){running=true;if(p.Id==pid)active=true;p.Dispose();}
      if(running)seen=true;else if(seen||DateTime.UtcNow>until)break;
      id=0;
      if(active && (DateTime.UtcNow-File.GetLastWriteTimeUtc(path)).TotalSeconds<1.2){
       try{string[] row=File.ReadAllText(path).Split(' ');if(row.Length==3 && int.TryParse(row[0],out id)&&id>=1&&id<=4&&int.TryParse(row[1],out g)&&int.TryParse(row[2],out v)&&g>=0&&g<=100&&v>=0&&v<=100){}else id=0;}catch(IOException){id=0;}
      }
     }
     Mix(samples,id,g*.01,v*.01);Marshal.Copy(samples,0,buf[i],960);
     if(waveOutWrite(h,hdr[i],len)!=0)break;q++;
    }
   }finally{waveOutReset(h);for(int i=0;i<3;i++){if(hdr[i]!=IntPtr.Zero){waveOutUnprepareHeader(h,hdr[i],len);Marshal.FreeHGlobal(hdr[i]);}Marshal.FreeHGlobal(buf[i]);}waveOutClose(h);}
  }
 }
}
