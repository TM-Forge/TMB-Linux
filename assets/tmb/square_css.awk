# Set every internal CSS radius to zero without collapsing distinct properties.
BEGIN { RS="\034"; ORS="" }
{
  rest=$0; out=""
  while (match(rest, /border(-[a-z-]+)?-radius:[^;\n]+;/)) {
    decl=substr(rest,RSTART,RLENGTH)
    name=substr(decl,1,index(decl,":"))
    out=out substr(rest,1,RSTART-1) name " 0 !important;"
    rest=substr(rest,RSTART+RLENGTH)
  }
  out=out rest
  n=split(out,lines,"\n"); seen=0
  for(i=1;i<=n;i++) {
    line=lines[i]
    if(line ~ /[{}]/)seen=0
    if(line ~ /^[[:space:]]*border-radius:[[:space:]]*0[[:space:]]*!important;[[:space:]]*$/) {
      if(seen)continue
      seen=1
    }
    printf "%s%s",line,(i<n?"\n":"")
  }
}
