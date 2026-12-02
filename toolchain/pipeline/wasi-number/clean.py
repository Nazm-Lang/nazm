import re,sys
t=open(sys.argv[1]).read().split("\n")
out=[]
for l in t:
    if l.startswith(("; ModuleID","source_filename","target ","attributes #","!","; Function Attrs")) : continue
    if "@llvm.lifetime" in l: continue
    l=re.sub(r", !\w[\w.]* !\d+","",l)
    l=re.sub(r" #\d+(?=\s|\{|$)","",l)
    l=re.sub(r" (noundef|nonnull|writeonly|readonly|local_unnamed_addr|unnamed_addr|nocapture|noalias)(?=[ ,)])","",l)
    l=re.sub(r" initializes\(\(.*?\)\)","",l)
    l=re.sub(r" (captures|range|dereferenceable|dereferenceable_or_null|memory)\([^)]*\)","",l)
    l=l.replace(" inbounds nuw"," inbounds").replace(" nusw","").replace("icmp samesign ","icmp ").replace(" disjoint","").replace(" nneg","")
    l=re.sub(r"= trunc (nuw )?(nsw )?","= trunc ",l)
    l=re.sub(r"@\.str(\.\d+)?",lambda m:"@.wn.str"+(m.group(1) or ""),l)
    out.append(l)
s="\n".join(out)
s=re.sub(r"\n{3,}","\n\n",s).strip("\n")+"\n"
open(sys.argv[2],"w").write(s)
