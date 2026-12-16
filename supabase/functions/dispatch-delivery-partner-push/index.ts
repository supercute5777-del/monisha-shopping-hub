import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
const cors={ "Access-Control-Allow-Origin": "https://monisha-shopping-hub-test.supercute5777.workers.dev",
  "Vary": "Origin", "Access-Control-Allow-Headers":"authorization, x-client-info, apikey, content-type", "Access-Control-Allow-Methods":"POST, OPTIONS" };
const reply=(status:number,body:Record<string,unknown>)=>new Response(JSON.stringify(body),{status,headers:{...cors,"Content-Type":"application/json"}});
function isUnregisteredFcmToken(result: any): boolean { const details=result?.error?.details; return Array.isArray(details)&&details.some((item:any)=>item?.errorCode==="UNREGISTERED"); }
function b64(input:Uint8Array|string){const bytes=typeof input==="string"?new TextEncoder().encode(input):input;let s="";for(const b of bytes)s+=String.fromCharCode(b);return btoa(s).replace(/=/g,"").replace(/\+/g,"-").replace(/\//g,"_");}
function pemBytes(pem:string){const body=pem.replace(/-----BEGIN PRIVATE KEY-----/g,"").replace(/-----END PRIVATE KEY-----/g,"").replace(/\s/g,"");const raw=atob(body);return Uint8Array.from(raw,c=>c.charCodeAt(0));}
async function googleAccessToken(email:string,keyText:string){const now=Math.floor(Date.now()/1000);const h=b64(JSON.stringify({alg:"RS256",typ:"JWT"}));const c=b64(JSON.stringify({iss:email,scope:"https://www.googleapis.com/auth/firebase.messaging",aud:"https://oauth2.googleapis.com/token",iat:now,exp:now+3600}));const unsigned=h+"."+c;const key=await crypto.subtle.importKey("pkcs8",pemBytes(keyText.replace(/\\n/g,"\n")),{name:"RSASSA-PKCS1-v1_5",hash:"SHA-256"},false,["sign"]);const sig=new Uint8Array(await crypto.subtle.sign("RSASSA-PKCS1-v1_5",key,new TextEncoder().encode(unsigned)));const response=await fetch("https://oauth2.googleapis.com/token",{method:"POST",headers:{"Content-Type":"application/x-www-form-urlencoded"},body:new URLSearchParams({grant_type:"urn:ietf:params:oauth:grant-type:jwt-bearer",assertion:unsigned+"."+b64(sig)})});const data=await response.json().catch(()=>({}));if(!response.ok||!data.access_token)throw new Error("Google OAuth token request failed");return String(data.access_token);}

Deno.serve(async(req:Request)=>{
 if(req.method==="OPTIONS")return new Response("ok",{headers:cors});
 if(req.method!=="POST")return reply(405,{error:"Method not allowed"});
 const url=Deno.env.get("SUPABASE_URL"),anon=Deno.env.get("SUPABASE_ANON_KEY"),serviceKey=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY"),project=Deno.env.get("FIREBASE_PROJECT_ID"),email=Deno.env.get("FIREBASE_CLIENT_EMAIL"),privateKey=Deno.env.get("FIREBASE_PRIVATE_KEY");
 if(!url||!anon||!serviceKey||!project||!email||!privateKey)return reply(500,{error:"Push configuration incomplete"});
 const auth=req.headers.get("Authorization");if(!auth?.startsWith("Bearer "))return reply(401,{error:"Sign in required"});
 const jwt=auth.slice(7).trim();const caller=createClient(url,anon,{auth:{persistSession:false,autoRefreshToken:false},global:{headers:{Authorization:"Bearer "+jwt}}});
 const {data:authData,error:authError}=await caller.auth.getUser(jwt);if(authError||!authData.user)return reply(401,{error:"Session invalid"});
 const body=await req.json().catch(()=>({}));const orderId=typeof body.order_id==="string"?body.order_id:"";
 if(!/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(orderId))return reply(400,{error:"Valid order_id required"});
 const service=createClient(url,serviceKey,{auth:{persistSession:false,autoRefreshToken:false}});const uid=authData.user.id;
 const [{data:profile},{data:order}]=await Promise.all([service.from("profiles").select("app_role,account_status").eq("id",uid).maybeSingle(),service.from("orders").select("id,shop_id,assigned_partner_id").eq("id",orderId).maybeSingle()]);
 if(!profile||profile.account_status!=="active"||!order)return reply(403,{error:"Active account and order required"});
 const isAdmin=profile.app_role==="admin";
 const isPartner=profile.app_role==="delivery_partner"&&order.assigned_partner_id===uid;
 const {data:shop}=await service.from("shops").select("owner_id,approval_status").eq("id",order.shop_id).maybeSingle();
 const isShopManager=profile.app_role==="shop_manager"&&shop?.owner_id===uid&&shop?.approval_status==="approved";
 if(!isAdmin&&!isPartner&&!isShopManager)return reply(403,{error:"Only Admin, the owning shop manager, or the assigned partner can dispatch partner notifications"});
 const staleBefore=new Date(Date.now()-30*60*1000).toISOString();
 await service.from("delivery_partner_push_events").update({delivery_status:"failed",last_error:"Recovered stale sending event for retry"}).eq("delivery_status","sending").lt("created_at",staleBefore);
 const query=service.from("delivery_partner_push_events").select("id,partner_id,title,body,attempt_count").eq("order_id",orderId).in("delivery_status",["pending","failed"]);
 const {data:events,error:eventError}=await query.order("created_at",{ascending:true}).limit(10);if(eventError)return reply(500,{error:"Could not read delivery notifications"});
 if(!events?.length)return reply(200,{success:true,sent:0,message:"No pending partner notifications"});
 let access:string;try{access=await googleAccessToken(email,privateKey);}catch{return reply(502,{error:"Firebase authentication failed"});}
 let sent=0,failed=0;
 for(const event of events){
  if(!isAdmin&&!isShopManager&&event.partner_id!==uid)continue;
  const {data:claimed}=await service.from("delivery_partner_push_events").update({delivery_status:"sending",attempt_count:Number(event.attempt_count||0)+1,last_error:null}).eq("id",event.id).in("delivery_status",["pending","failed"]).select("id").maybeSingle();if(!claimed)continue;
  const {data:devices,error:deviceError}=await service.from("customer_push_tokens").select("id,fcm_token").eq("customer_id",event.partner_id);
  if(deviceError||!devices?.length){await service.from("delivery_partner_push_events").update({delivery_status:"failed",last_error:deviceError?.message||"No registered partner device"}).eq("id",event.id);failed++;continue;}
  const errors:string[]=[];
  let accepted=0;
  for(const device of devices){const res=await fetch("https://fcm.googleapis.com/v1/projects/"+encodeURIComponent(project)+"/messages:send",{method:"POST",headers:{Authorization:"Bearer "+access,"Content-Type":"application/json"},body:JSON.stringify({message:{token:device.fcm_token,notification:{title:event.title,body:event.body},data:{title:event.title,body:event.body,order_id:orderId,url:"/delivery.html"},webpush:{headers:{Urgency:"high"}}}})});const result=await res.json().catch(()=>({}));if(res.ok){accepted++;}else if(isUnregisteredFcmToken(result)){const {error:deleteError}=await service.from("customer_push_tokens").delete().eq("id",device.id).eq("customer_id",event.partner_id).eq("fcm_token",device.fcm_token);errors.push(deleteError?"Expired device token cleanup failed.":"Expired device token removed.");}else errors.push(String(result.error?.message||"FCM send failed").slice(0,200));}
  if(accepted>0){await service.from("delivery_partner_push_events").update({delivery_status:"sent",sent_at:new Date().toISOString(),last_error:errors.length?errors.join("; ").slice(0,1000):null}).eq("id",event.id);sent++;}else{await service.from("delivery_partner_push_events").update({delivery_status:"failed",last_error:errors.join("; ").slice(0,1000)||"No device accepted the message"}).eq("id",event.id);failed++;}
 }
 return reply(200,{success:failed===0,sent,failed});
});