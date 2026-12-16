import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
const cors={"Access-Control-Allow-Origin": "https://monisha-shopping-hub-test.supercute5777.workers.dev",
  "Vary": "Origin","Access-Control-Allow-Headers":"authorization, x-client-info, apikey, content-type","Access-Control-Allow-Methods":"POST, OPTIONS"};
const reply=(status:number,body:Record<string,unknown>)=>new Response(JSON.stringify(body),{status,headers:{...cors,"Content-Type":"application/json"}});
function isUnregisteredToken(result: any): boolean {
  const details = result?.error?.details;
  return Array.isArray(details) && details.some((item: any) => item?.errorCode === "UNREGISTERED");
}

function b64(input:Uint8Array|string){const bytes=typeof input==="string"?new TextEncoder().encode(input):input;let s="";for(const b of bytes)s+=String.fromCharCode(b);return btoa(s).replace(/=/g,"").replace(/\+/g,"-").replace(/\//g,"_");}
function pemBytes(pem:string){const body=pem.replace(/-----BEGIN PRIVATE KEY-----/g,"").replace(/-----END PRIVATE KEY-----/g,"").replace(/\s/g,"");const raw=atob(body);return Uint8Array.from(raw,c=>c.charCodeAt(0));}
async function googleToken(email:string,keyText:string){const now=Math.floor(Date.now()/1000);const h=b64(JSON.stringify({alg:"RS256",typ:"JWT"}));const c=b64(JSON.stringify({iss:email,scope:"https://www.googleapis.com/auth/firebase.messaging",aud:"https://oauth2.googleapis.com/token",iat:now,exp:now+3600}));const u=h+"."+c;const key=await crypto.subtle.importKey("pkcs8",pemBytes(keyText.replace(/\\n/g,"\n")),{name:"RSASSA-PKCS1-v1_5",hash:"SHA-256"},false,["sign"]);const sig=new Uint8Array(await crypto.subtle.sign("RSASSA-PKCS1-v1_5",key,new TextEncoder().encode(u)));const res=await fetch("https://oauth2.googleapis.com/token",{method:"POST",headers:{"Content-Type":"application/x-www-form-urlencoded"},body:new URLSearchParams({grant_type:"urn:ietf:params:oauth:grant-type:jwt-bearer",assertion:u+"."+b64(sig)})});const d=await res.json().catch(()=>({}));if(!res.ok||!d.access_token)throw new Error("Firebase authentication failed");return String(d.access_token);}

Deno.serve(async(req:Request)=>{
 if(req.method==="OPTIONS")return new Response("ok",{headers:cors});if(req.method!=="POST")return reply(405,{error:"Method not allowed"});
 const url=Deno.env.get("SUPABASE_URL"),anon=Deno.env.get("SUPABASE_ANON_KEY"),sk=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY"),project=Deno.env.get("FIREBASE_PROJECT_ID"),email=Deno.env.get("FIREBASE_CLIENT_EMAIL"),pk=Deno.env.get("FIREBASE_PRIVATE_KEY");
 if(!url||!anon||!sk||!project||!email||!pk)return reply(500,{error:"Push configuration incomplete"});
 const auth=req.headers.get("Authorization");if(!auth?.startsWith("Bearer "))return reply(401,{error:"Sign in required"});
 const jwt=auth.slice(7).trim(),caller=createClient(url,anon,{auth:{persistSession:false,autoRefreshToken:false},global:{headers:{Authorization:"Bearer "+jwt}}});
 const {data:ad,error:ae}=await caller.auth.getUser(jwt);if(ae||!ad.user)return reply(401,{error:"Session invalid"});
 const body=await req.json().catch(()=>({})),orderId=typeof body.order_id==="string"?body.order_id:"";
 if(!/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(orderId))return reply(400,{error:"Valid order_id required"});
 const svc=createClient(url,sk,{auth:{persistSession:false,autoRefreshToken:false}}),uid=ad.user.id;
 const [{data:profile},{data:order}]=await Promise.all([svc.from("profiles").select("app_role,account_status").eq("id",uid).maybeSingle(),svc.from("orders").select("id,customer_id,shop_id,assigned_partner_id").eq("id",orderId).maybeSingle()]);
 if(!profile||profile.account_status!=="active"||!order)return reply(403,{error:"Active account and order required"});
 let allowed=profile.app_role==="admin"||order.customer_id===uid||order.assigned_partner_id===uid;
 if(!allowed&&profile.app_role==="shop_manager"){const {data:shop}=await svc.from("shops").select("id").eq("id",order.shop_id).eq("owner_id",uid).eq("approval_status","approved").maybeSingle();allowed=!!shop;}
 if(!allowed)return reply(403,{error:"Order access denied"});
 const staleBefore=new Date(Date.now()-30*60*1000).toISOString();await svc.from("order_workflow_push_events").update({delivery_status:"failed",last_error:"Recovered stale sending event for retry"}).eq("delivery_status","sending").lt("created_at",staleBefore);
 const {data:events,error}=await svc.from("order_workflow_push_events").select("id,recipient_id,title,body,attempt_count").eq("order_id",orderId).in("delivery_status",["pending","failed"]).order("created_at",{ascending:true}).limit(20);
 if(error)return reply(500,{error:"Could not read workflow notifications"});if(!events?.length)return reply(200,{success:true,sent:0,message:"No pending admin/shop notifications"});
 let access:string;try{access=await googleToken(email,pk)}catch{return reply(502,{error:"Firebase authentication failed"});}
 let sent=0,failed=0;
 for(const e of events){const {data:claim}=await svc.from("order_workflow_push_events").update({delivery_status:"sending",attempt_count:Number(e.attempt_count||0)+1,last_error:null}).eq("id",e.id).in("delivery_status",["pending","failed"]).select("id").maybeSingle();if(!claim)continue;
  const {data:devices,error:de}=await svc.from("customer_push_tokens").select("id,fcm_token").eq("customer_id",e.recipient_id);if(de||!devices?.length){await svc.from("order_workflow_push_events").update({delivery_status:"failed",last_error:de?.message||"No registered device"}).eq("id",e.id);failed++;continue;}
  let accepted=0;const errs:string[]=[];for(const device of devices){const res=await fetch("https://fcm.googleapis.com/v1/projects/"+encodeURIComponent(project)+"/messages:send",{method:"POST",headers:{Authorization:"Bearer "+access,"Content-Type":"application/json"},body:JSON.stringify({message:{token:device.fcm_token,notification:{title:e.title,body:e.body},data:{title:e.title,body:e.body,order_id:orderId,url:"/?tab=orders"},webpush:{headers:{Urgency:"high"}}}})});const result=await res.json().catch(()=>({}));if(res.ok)accepted++;else if(isUnregisteredToken(result)){const {error:deleteError}=await svc.from("customer_push_tokens").delete().eq("id",device.id).eq("customer_id",e.recipient_id).eq("fcm_token",device.fcm_token);errs.push(deleteError?"Expired device token could not be removed.":"An expired device token was removed.");}else errs.push(String(result.error?.message||"FCM send failed").slice(0,200));}
  if(accepted>0){await svc.from("order_workflow_push_events").update({delivery_status:"sent",sent_at:new Date().toISOString(),last_error:errs.length?errs.join("; ").slice(0,1000):null}).eq("id",e.id);sent++;}else{await svc.from("order_workflow_push_events").update({delivery_status:"failed",last_error:errs.join("; ").slice(0,1000)||"No device accepted the message"}).eq("id",e.id);failed++;}
 }
 return reply(200,{success:failed===0,sent,failed});
});