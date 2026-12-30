using System;
using System.Net;
using System.Net.Sockets;
using System.Diagnostics;
using System.Threading;
using System.Collections.Concurrent;
using System.Collections.Generic;
public sealed class PortWatch {
 readonly Stopwatch clock=Stopwatch.StartNew();
 readonly ConcurrentQueue<string> events=new ConcurrentQueue<string>();
 readonly object gate=new object();
 readonly string host;
 volatile bool stop;
 public volatile bool Fast;
 string control="www.iana.org";
 int epoch,check;
 class Probe {
  public int Port,Good,Lost,Streak,Check;
  public long FailedAt=-100000,Last=-100000,Down=-1,Max;
  public string Target="-";
  public volatile bool Off;
 }
 readonly List<Probe> probes=new List<Probe>();
 public PortWatch(string address,int[] ports) {
  host=address;
  foreach(int port in ports) probes.Add(new Probe{Port=port});
  foreach(Probe item in probes) {
   Probe p=item;
   new Thread(()=>Run(p)){IsBackground=true}.Start();
  }
 }
 static int Read(byte[] b,int i){return b[i]*256+b[i+1];}
 string Query(int port,string name) {
  try {
   var q=new List<byte>(Guid.NewGuid().ToByteArray()); q.RemoveRange(2,14);
   q.AddRange(new byte[]{1,0,0,1,0,0,0,0,0,0});
   foreach(string part in name.Split('.')){
    q.Add((byte)part.Length);
    q.AddRange(System.Text.Encoding.ASCII.GetBytes(part));
   }
   q.AddRange(new byte[]{0,0,1,0,1});
   using(var u=new UdpClient(AddressFamily.InterNetwork)){
    u.Client.ReceiveTimeout=400;
    u.Connect(IPAddress.Parse(host),port);
    u.Send(q.ToArray(),q.Count);
    IPEndPoint peer=null;
    byte[] b=u.Receive(ref peer);
    if(b.Length<q.Count||b[0]!=q[0]||b[1]!=q[1]||(b[2]&250)!=128||Read(b,4)!=1)return "INVALID";
    for(int i=12;i<q.Count;i++)if(b[i]!=q[i])return "QUESTION";
    int rc=b[3]&15;
    if(rc==3)return "NXDOMAIN";
    if(rc!=0)return "RCODE"+rc;
    int j=q.Count;
    for(int n=Read(b,6);n>0;n--){
     while(b[j]!=0 && b[j]<64)j+=1+b[j];
     j+=b[j]==0?1:2;
     int len=Read(b,j+8);
     if(j+10+len>b.Length)return "SHORT";
     if(Read(b,j)==1&&Read(b,j+2)==1&&len==4)return b[j+10]==0||b[j+10]==127?"SINK":"A";
     j+=10+len;
    }
    return "NODATA";
   }
  } catch(SocketException e){return e.SocketErrorCode.ToString();}
  catch(Exception){return "INVALID";}
 }
 void Run(Probe p){
  while(!stop){
   if(p.Off){Thread.Sleep(200);continue;}
   long start=clock.ElapsedMilliseconds;
   int e,c;
   string name;
   lock(gate){e=epoch;c=check;name=control;}
   string result=Query(p.Port,name);
   lock(gate){
    if(e!=epoch||p.Off)continue;
    p.Last=clock.ElapsedMilliseconds;
    string prefix=DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss.fff")+" UDP="+p.Port+" ";
    if(result=="A"){
     p.Good++;
     p.Streak++;
     if(p.Down>=0){
      long ms=p.Last-p.Down;
      p.Max=Math.Max(p.Max,ms);
      events.Enqueue(prefix+"UP estimated_ms="+ms);
      p.Down=-1;
     }
    }else{
     p.Lost++;
     p.Streak=0;
     p.FailedAt=p.Last;
     if(p.Down<0){
      p.Down=start;
      events.Enqueue(prefix+"FAIL "+result+" control="+name);
     }
    }
   }
   if(c!=p.Check){
    var target=Query(p.Port,"example.com");
    lock(gate){if(check==c){p.Target=target;p.Check=c;}}
   }
   while(!stop && clock.ElapsedMilliseconds-start<(Fast?500:10000)){
    lock(gate){if(e!=epoch||c!=check)break;}
    Thread.Sleep(40);
   }
  }
 }
 bool All(Predicate<Probe> f){return probes.TrueForAll(p=>p.Off||f(p));}
 // Ports of disconnected tunnels are neither queried nor counted.
 public void SetTunnels(int[] connected){
  lock(gate)foreach(var p in probes){
   bool off=p.Port>5310&&p.Port<5316&&Array.IndexOf(connected,p.Port-5310)<0;
   if(off==p.Off)continue;
   p.Off=off;p.Down=-1;p.Streak=0;p.FailedAt=-100000;p.Last=-100000;
   events.Enqueue(DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss.fff")+" UDP="+p.Port+(off?" TUNNEL_OFF":" TUNNEL_ON"));
  }
 }
 public int[] Ports {get{lock(gate){var a=new List<int>();foreach(var p in probes)if(!p.Off)a.Add(p.Port);return a.ToArray();}}}
 public int LostTotal {get{lock(gate){int n=0;foreach(var p in probes)if(!p.Off)n+=p.Lost;return n;}}}
 public long WorstMs {get{lock(gate){long n=0;foreach(var p in probes)if(!p.Off)n=Math.Max(n,Math.Max(p.Max,p.Down<0?0:clock.ElapsedMilliseconds-p.Down));return n;}}}
 public void Begin(string domain){
  lock(gate){
   control=("."+domain).EndsWith(".iana.org")||domain=="org"?"www.example.net":"www.iana.org";
   epoch++;
   Fast=true;
   foreach(var p in probes){p.Good=p.Lost=0;p.Max=0;p.Target="-";}
  }
 }
 public void Verify(){lock(gate){check++;}}
 public bool Verified {get{lock(gate)return All(p=>p.Check==check);}}
 public bool Matches(bool blocked){
  lock(gate)return All(p=>p.Check==check&&(blocked?(p.Target=="NXDOMAIN"||p.Target=="SINK"):p.Target=="A"));
 }
 public bool Recovering {get{lock(gate)return probes.Exists(p=>!p.Off&&p.FailedAt>=0&&p.Streak<6);}}
 public bool Ready {get{lock(gate)return All(p=>(p.FailedAt<0||p.Streak>=6)&&p.Streak>0&&clock.ElapsedMilliseconds-p.Last<12000);}}
 public bool Stable {get{lock(gate)return All(p=>p.Streak>=6&&p.Good>=6&&clock.ElapsedMilliseconds-p.Last<1800);}}
 public bool Clean {get{lock(gate)return All(p=>p.Lost==0);}}
 public string[] Report(){
  lock(gate)return probes.ConvertAll(p=>"UDP="+p.Port+" OK="+p.Good+" LOST="+p.Lost+" MAX_EST_MS="+Math.Max(p.Max,p.Down<0?0:clock.ElapsedMilliseconds-p.Down)+" STATE="+(p.Off?"OFF":clock.ElapsedMilliseconds-p.Last>=12000?"STALE":p.Down<0?"UP":"FAIL")+" TARGET="+p.Target).ToArray();
 }
 public string Pop(){
  string line;
  return events.TryDequeue(out line)?line:null;
 }
 public void Close(){stop=true;}
}
