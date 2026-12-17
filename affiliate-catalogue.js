/* Affiliate catalogue extension for Monisha Shopping Hub.
   Customer sees one mixed catalogue; affiliate origin and tracking stay admin-only.
   Requires Supabase migration 202612170001_affiliate_catalogue.sql. */
(()=>{'use strict';
const URL='https://hagyetelvyadnuqtqxlr.supabase.co';
const KEY='sb_publishable_skz5Lfz44okOgoKzI3GCtQ_9MPyL6su';
const esc=s=>String(s??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
const safeUrl=s=>{try{const u=new URL(String(s));return u.protocol==='https:'?u.href:''}catch{return ''}};
let rows=[];
async function load(){try{const r=await fetch(URL+'/rest/v1/affiliate_products?select=id,title,description,category,image_url,price_display,partner_url&status=eq.active&order=updated_at.desc',{headers:{apikey:KEY,Authorization:'Bearer '+KEY}});if(!r.ok)throw Error('Affiliate catalogue HTTP '+r.status);rows=await r.json();}catch(e){console.warn('Affiliate catalogue not loaded:',e.message);rows=[];}}
function card(p){const link=safeUrl(p.partner_url),img=safeUrl(p.image_url);if(!link)return '';return '<article class="card msh-affiliate-card" style="display:flex;flex-direction:column;min-width:0"><div class="pic" style="height:150px;min-height:150px;overflow:hidden">'+(img?'<img src="'+esc(img)+'" alt="'+esc(p.title)+'" loading="lazy" style="width:100%;height:100%;object-fit:cover">':'🛍️')+'</div><div class="pad" style="display:flex;flex-direction:column;flex:1"><div class="name">'+esc(p.title)+'</div><div class="muted">'+esc(p.category||'')+'</div><div class="muted">'+esc(p.description||'')+'</div><div class="price">'+esc(p.price_display||'দাম দেখতে Partner Store-এ যান')+'</div><button class="small" style="margin-top:auto" onclick="window.open('+JSON.stringify(link)+',\'_blank\',\'noopener,noreferrer\')">Buy Now</button></div></article>';}
function append(){if(!rows.length||!['home','products','store','categories','shops'].includes(window.tab))return;const view=document.getElementById('view');if(!view||view.querySelector('.msh-affiliate-grid'))return;const section=document.createElement('section');section.innerHTML='<div class="section">আরও অনলাইন পণ্য</div><div class="notice">Partner Store-এ কেনাকাটা সম্পন্ন হবে। পণ্যের দাম ও স্টক সেখানে যাচাই করুন।</div><div class="grid msh-affiliate-grid">'+rows.map(card).join('')+'</div>';view.appendChild(section);}
const oldRender=window.render;if(typeof oldRender==='function')window.render=function(){oldRender.apply(this,arguments);append();};
load().then(()=>{if(typeof window.render==='function')window.render();});
})();
