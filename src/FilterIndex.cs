using System;
using System.IO;
using System.Collections.Generic;
using System.Text.RegularExpressions;
public class DiversionFilterIndex {
 readonly Dictionary<string,string> map=new Dictionary<string,string>(StringComparer.OrdinalIgnoreCase);
 static readonly Regex valid=new Regex(@"^[a-zA-Z0-9_.-]+\.[a-zA-Z0-9_.-]+$",RegexOptions.Compiled);
 public void AddSource(string path,int i){string id=i.ToString();foreach(string raw in File.ReadLines(path)){string s=raw.Trim();if(s.Length==0||s.StartsWith("#"))continue;string d; if(s.StartsWith("local=/")||s.StartsWith("server=/")||s.StartsWith("address=/")){var a=s.Split('/');if(a.Length<3)continue;d=a[1];}else{var a=s.Split((char[])null,StringSplitOptions.RemoveEmptyEntries);d=a[0];if((d=="0.0.0.0"||d=="127.0.0.1"||d=="::")&&a.Length>1)d=a[1];}if(!valid.IsMatch(d))continue;string m;if(!map.TryGetValue(d,out m))map[d]=id;else if(m!=id&&!m.EndsWith(","+id))map[d]=m+","+id;}}
 public int Save(string rules,string output){int missing=0;using(var w=new StreamWriter(output)){foreach(string s in File.ReadLines(rules)){if(!s.StartsWith("local=/")||!s.EndsWith("/"))throw new InvalidDataException("Invalid rule");string d=s.Substring(7,s.Length-8);string m;if(!map.TryGetValue(d,out m)){m="";missing++;}w.WriteLine(d+"\t"+m);}}return missing;}
 public void Load(string path){map.Clear();foreach(string s in File.ReadLines(path)){int p=s.LastIndexOf('\t');if(p<=0)throw new InvalidDataException("Invalid index");map.Add(s.Substring(0,p),s.Substring(p+1));}}
 public int[] Match(string domain){string d=domain.TrimEnd('.');string m;while(d.Length>0){if(map.TryGetValue(d,out m)){if(m.Length==0)return new int[0];return Array.ConvertAll(m.Split(','),int.Parse);}int p=d.IndexOf('.');if(p<0)break;d=d.Substring(p+1);}return new int[0];}
}
