/*
 * GP-Next 0.16.31 large-package import override.
 * Served by PayloadServer at /assets/mod-package-picker-BSXKTWcy.js.
 * Original payload under rawfile/game/ is intentionally left untouched.
 */
import{t as e}from"./dist-js-BIrUWwql.js";
import{a as t,i as n,n as r}from"./dist-js-B2KYk138.js";
import{t as i}from"./pack-snapshot-BkC_Auy5.js";
import{f as gpInvoke}from"./cloud-json-CLQ3rLE_.js";
var NATIVE_CHUNK_BYTES=1048576;
function nativePath(value){return String(value||``).trim().replace(/\\/g,`/`);}
function invalidUtf8(path){return Object.assign(Error(`Package file is not valid UTF-8: ${path}`),{code:`FILES_INVALID_UTF8`});}
function makeNativeSnapshot(info){
 let sizes=new Map(info.files.map(file=>[file.path,file.length]));
 let sync=new Map((info.syncFiles||[]).map(file=>[file.path,Uint8Array.from(atob(file.base64),char=>char.charCodeAt(0))]));
 let decoder=new TextDecoder(`utf-8`,{fatal:true});
 let snapshot={
  digest:info.digest,
  nativeSnapshotId:info.snapshotId,
  listPaths:()=>info.files.map(file=>file.path),
  sizeOf(path){let key=nativePath(path);return sizes.has(key)?sizes.get(key):null;},
  readBytes(path){
   let key=nativePath(path);
   if(sync.has(key))return sync.get(key).slice();
   if(!sizes.has(key))return null;
   throw Object.assign(Error(`Large prepared snapshot file requires async read: ${key}`),{code:`GP_NEXT_SNAPSHOT_ASYNC_READ_REQUIRED`});
  },
  readText(path){
   let bytes=snapshot.readBytes(path);
   if(bytes===null)return null;
   try{return decoder.decode(bytes);}catch(err){throw invalidUtf8(path);}
  },
  async readBytesAsync(path){
   let key=nativePath(path);
   if(sync.has(key))return sync.get(key).slice();
   let total=sizes.get(key);
   if(total===undefined)return null;
   let out=new Uint8Array(total),offset=0;
   while(offset<total){
    let want=Math.min(total-offset,NATIVE_CHUNK_BYTES);
    let chunk=await gpInvoke(`gp_next_read_prepared_snapshot_chunk`,{snapshotId:info.snapshotId,path:key,offset,length:want});
    if(!(chunk instanceof Uint8Array))throw Error(`Prepared snapshot chunk is not bytes: ${key}`);
    if(chunk.length===0||chunk.length>want)throw Error(`Prepared snapshot chunk length invalid: ${key}`);
    out.set(chunk,offset);
    offset+=chunk.length;
   }
   return out;
  },
  async readTextAsync(path){
   let bytes=await snapshot.readBytesAsync(path);
   if(bytes===null)return null;
   try{return decoder.decode(bytes);}catch(err){throw invalidUtf8(path);}
  }
 };
 return Object.freeze(snapshot);
}
async function a({directory:a=!1}={}){
 let o=await e({directory:a,recursive:a,multiple:!1,...a?{}:{filters:[{name:`Mod ZIP`,extensions:[`zip`]}]}});
 if(o===null)return null;
 if(typeof o!==`string`)throw Error(`Select one mod package`);
 let prepared=await gpInvoke(`gp_next_prepare_large_snapshot`,{source:o});
 if(prepared&&prepared.useNative)return makeNativeSnapshot(prepared);
 let s=a?`selection`:`selection.zip`,c=e=>{if(e!==s&&!e.startsWith(s+`/`))throw Error(`Read is outside the selected mod`);return o.replace(/[\\/]+$/,``)+e.slice(s.length)};
 return i(s,{lstat:e=>r(c(e)),readDir:e=>n(c(e)),readFile:e=>t(c(e))});
}
export{a as pickModPackage};
