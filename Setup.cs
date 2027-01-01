// Rebuild the four mod packages using only the player's local game as a reference.
// The input pak is opened for reading only. No game code is executed here.
using System;
using System.IO;
using System.IO.Compression;
using System.Collections.Generic;
using System.Security.Cryptography;
using System.Diagnostics;
using System.Text;
using System.Linq;

public static class BastionSetup {
    const string Manifest = "0b267399a579be8420bd07301ca76df7b8e394743f55350137eef2bdcbe9d9be";
    const string Base = "PacificTogether-0.9.7-dev-2cef57d";
    const string Mods = @"Binaries\Win64\ue4ss\Mods\";
    const string StockPak = @"Content\Paks\pakchunk0-WindowsNoEditor.pak";

    static string Hash(byte[] bytes) {
        using (var h = SHA256.Create())
            return BitConverter.ToString(h.ComputeHash(bytes)).Replace("-", "").ToLowerInvariant();
    }

    static void Check(bool ok, string error) {
        if (!ok) throw new InvalidDataException(error);
    }

    static byte[] Take(BinaryReader r, int n) {
        Check(n >= 0 && n <= 160000000, "Invalid block length");
        byte[] b = r.ReadBytes(n);
        if (b.Length != n) throw new EndOfStreamException();
        return b;
    }

    static byte[] ReadAsset(BinaryReader r, FileStream stock) {
        int length = r.ReadInt32(), compressed = r.ReadInt32(), blocks = r.ReadInt32();
        Check(length > 0 && length < 4000000 && blocks > 0 && blocks < 128, "Bad reference");
        var data = new byte[length];
        using (var dest = new MemoryStream(data, true)) {
            for (int i=0; i<blocks; i++) {
                stock.Position = r.ReadInt64();
                int n = r.ReadInt32();
                Check(n>0 && n<=4000000 && stock.Position+n <= stock.Length, "Bad block");
                var buf = new BinaryReader(stock, Encoding.UTF8, true);
                byte[] part = Take(buf,n);
                if (compressed==0) dest.Write(part,0,n);
                else using (var dz = new DeflateStream(new MemoryStream(part),CompressionMode.Decompress))
                    dz.CopyTo(dest);
            }
            Check(dest.Position == length, "Incorrect reference length");
        }
        Check(SHA256.Create().ComputeHash(data).SequenceEqual(Take(r,32)),
            "Different game build. The local assets do not match Pacific Drive 1.15.0.");
        return data;
    }

    static byte[] Build(byte[] patch, string source) {
        using (var stock = File.OpenRead(source))
        using (var dz = new DeflateStream(new MemoryStream(patch),CompressionMode.Decompress))
        using (var r = new BinaryReader(dz)) {
            Check(Encoding.ASCII.GetString(Take(r,5))=="PDAD1","Unknown patch");
            int length=r.ReadInt32(), count=r.ReadInt32();
            Check(length>0 && length<=160000000 && count>0 && count<=32, "Invalid patch");
            var refs = new byte[count][];
            for (int i=0;i<count;i++) refs[i]=ReadAsset(r,stock);
            var result=new byte[length];
            int pos=0;
            while(pos<length) {
                int op=r.ReadByte(), n=r.ReadInt32();
                Check(op<=2 && n>0 && n<=length-pos,"Invalid operation");
                if(op==0) {
                    int left=n;
                    while(left>0) {
                        int got=r.Read(result,pos+n-left,left);
                        if(got<=0) throw new EndOfStreamException();
                        left-=got;
                    }
                } else {
                    int idx=r.ReadInt32(), start=r.ReadInt32();
                    byte[] src=op==1 ? refs[idx] : result;
                    Check(start>=0 && start<=(op==1 ? src.Length : pos)-n, "Invalid copy");
                    Buffer.BlockCopy(src,start,result,pos,n);
                }
                pos+=n;
            }
            return result;
        }
    }

    // Mesh byte planes are grouped in the download so ZIP compresses repeated vertex attributes.
    static byte[] Mesh(byte[] data) {
        int headerSize = data[0]==66 ? 5 : 7;
        int heads=BitConverter.ToInt32(data,6), vertices=BitConverter.ToInt32(data,10);
        int start=14+heads, v=0, index=start+22*vertices;
        byte[] result=new byte[data.Length-8];
        Buffer.BlockCopy(data,0,result,0,6);
        int p=6;
        for(int pos=14;pos<start;pos+=headerSize) {
            Buffer.BlockCopy(data,pos,result,p,headerSize); p+=headerSize;
            int n=BitConverter.ToUInt16(data,pos+headerSize-4);
            int m=BitConverter.ToUInt16(data,pos+headerSize-2);
            for (int j=0;j<n;j++,v++)
                for(int c=0;c<22;c++) result[p++]=data[start+c*vertices+v];
            Buffer.BlockCopy(data,index,result,p,2*m); index+=2*m; p+=2*m;
        }
        Check(v==vertices && p==result.Length && index==data.Length,"Invalid mesh");
        return result;
    }

    class Entry {
        public string Name, Dest, Input, Backup, Stage, Digest, Source;
        public string[] Originals;
        public bool Delta, PackedMesh;
    }

    static void Plain(string p) {
        for (string t = p; !String.IsNullOrEmpty(t); t = Path.GetDirectoryName(t)) {
            if (Directory.Exists(t) || File.Exists(t))
                Check((File.GetAttributes(t)&FileAttributes.ReparsePoint)==0,"Link in target path: "+t);
        }
    }
    static void MakeParent(string p) { Directory.CreateDirectory(Path.GetDirectoryName(p)); }
    static void Closed() {
        Check(Process.GetProcessesByName("PenDriverPro-Win64-Shipping").Length==0,
              "Close Pacific Drive before starting setup.");
    }
    public static void Run(string package, string root, string operation) {
        Closed();
        root=Path.GetFullPath(root);
        package=Path.GetFullPath(package);
        if(Directory.Exists(Path.Combine(root,"PenDriverPro"))) root=Path.Combine(root,"PenDriverPro");
        string source = Path.Combine(root,StockPak);
        string backup = Path.Combine(Path.GetDirectoryName(root),"Bastion-Backup-0.1.0");
        bool undo=operation=="undo";
        Check(operation=="install" || undo || operation=="check","Bad operation");
        Plain(root);
        Plain(backup);
        Check(File.Exists(source) && new FileInfo(source).Length==6112574111L,
              "Choose the Pacific Drive game folder. Supported build: Steam 1.15.0.");
        Check(File.Exists(Path.Combine(root,Mods+@"PacificTogetherNative\dlls\main.dll")) &&
              File.Exists(Path.Combine(root,Mods+@"PacificTogether\enabled.txt")) &&
              File.Exists(Path.Combine(root,Mods+@"PacificTogetherNative\enabled.txt")) &&
              File.Exists(Path.Combine(root,Mods+@"PacificTogether\version.txt")) &&
              File.ReadAllText(Path.Combine(root,Mods+@"PacificTogether\version.txt")).Trim()==Base,
              "Install the Pacific Together 0.9.7 nexus build first. See README.md.");
        string marker=Path.Combine(backup,"installed.txt");
        if (undo) Check(File.Exists(marker) && File.ReadAllText(marker)==Manifest,
                       "Backup not found or wrong version.");
        else Check(!Directory.Exists(backup),"Backup already exists. Keep it and use Undo.cmd first.");
        byte[] manifest=File.ReadAllBytes(Path.Combine(package,"manifest.tsv"));
        Check(Hash(manifest)==Manifest,"Manifest mismatch");
        var items=new List<Entry>();
        foreach(string row in Encoding.UTF8.GetString(manifest).Split(new[]{'\n'},StringSplitOptions.RemoveEmptyEntries)) {
            var a=row.Split('\t');
            var e=new Entry();
            e.Name=a[0].Replace('/','\\');
            e.Digest=a[1]; e.Source=a[2];
            e.Originals=a[3]=="-" ? new string[0] : a[3].Split(',');
            e.Dest=Path.Combine(root,e.Name);
            e.Delta=e.Name.EndsWith(".pak");
            e.PackedMesh=e.Name.EndsWith(".bin");
            e.Input=e.PackedMesh ? Path.Combine(package,"Patch",Path.GetFileName(e.Name)+".mesh") : e.Delta ? Path.Combine(package,"Patch",Path.GetFileName(e.Name)+".delta") : Path.Combine(package,"Mod",e.Name);
            e.Backup=Path.Combine(backup,"Original",e.Name);
            e.Stage=Path.Combine(backup,"Staging",e.Name);
            Plain(e.Dest); Plain(e.Backup); Plain(e.Stage);
            bool exists=File.Exists(e.Dest);
            if(undo) {
                Check(exists && Hash(File.ReadAllBytes(e.Dest))==e.Digest,"Changed since installation: "+e.Name);
                if(e.Originals.Length>0) Check(File.Exists(e.Backup) && e.Originals.Contains(Hash(File.ReadAllBytes(e.Backup))),
                    "Invalid backup: "+e.Name);
            } else {
                if(e.Originals.Length>0) Check(exists && e.Originals.Contains(Hash(File.ReadAllBytes(e.Dest))),
                    "Expected the original Pacific Together file: "+e.Name);
                else Check(!exists && !Directory.Exists(e.Dest),"Existing mod file: "+e.Name);
                Check(File.Exists(e.Input) && Hash(File.ReadAllBytes(e.Input))==e.Source,"Damaged download: "+e.Name);
            }
            items.Add(e);
        }
        if(!undo) {
            var generated = new Dictionary<Entry, byte[]>();
            foreach(var e in items) {
                byte[] data=File.ReadAllBytes(e.Input);
                Check(Hash(data)==e.Source,"Damaged input: "+e.Name);
                if(e.PackedMesh) data=Mesh(data);
                if(e.Delta) {
                    Console.WriteLine("Building "+Path.GetFileName(e.Name));
                    data=Build(data,source);
                }
                Check(Hash(data)==e.Digest,"Output mismatch: "+e.Name);
                if(operation=="install") generated.Add(e,data);
            }
            if(operation=="check") { Console.WriteLine("Checks passed: "+items.Count+" files."); return; }
            Closed();
            Directory.CreateDirectory(backup);
            foreach(var e in items) {
                MakeParent(e.Stage);
                File.WriteAllBytes(e.Stage,generated[e]);
                if(e.Originals.Length>0) {
                    MakeParent(e.Backup);
                    File.Copy(e.Dest,e.Backup);
                }
            }
        }
        Closed();
        var changed=new Stack<Entry>();
        try {
            foreach(var e in items) {
                if(undo) {
                    Check(Hash(File.ReadAllBytes(e.Dest))==e.Digest,"Target changed: "+e.Name);
                    MakeParent(e.Stage);
                    File.Move(e.Dest,e.Stage);
                    changed.Push(e);
                    if(e.Originals.Length>0) File.Copy(e.Backup,e.Dest);
                } else {
                    MakeParent(e.Dest);
                    if(e.Originals.Length>0) {
                        Check(e.Originals.Contains(Hash(File.ReadAllBytes(e.Dest))),"Target changed: "+e.Name);
                        File.Replace(e.Stage,e.Dest,null);
                    } else File.Move(e.Stage,e.Dest);
                    changed.Push(e);
                    Check(Hash(File.ReadAllBytes(e.Dest))==e.Digest,"Invalid output: "+e.Name);
                }
            }
            if(!undo) File.WriteAllText(marker,Manifest);
            else Directory.Move(backup,backup+"-restored-"+DateTime.Now.ToString("yyyyMMdd-HHmmssfff"));
        } catch {
            while(changed.Count>0) {
                var e=changed.Pop();
                if(undo) File.Copy(e.Stage,e.Dest,true);
                else if(e.Originals.Length>0) File.Copy(e.Backup,e.Dest,true);
                else if(File.Exists(e.Dest) && Hash(File.ReadAllBytes(e.Dest))==e.Digest) File.Move(e.Dest,e.Stage);
            }
            throw;
        }
        Console.WriteLine(undo ? "Original files restored." : "Bastion installed. Backup: "+backup);
    }
}
