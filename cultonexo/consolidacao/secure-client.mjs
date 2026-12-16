// CultoNexo secure module client. Inject the authenticated Supabase client.
export const MODULES=Object.freeze(['contagem','cafe','financeiro','escalas','consolidacao']);
export function contactUrl(phone,channel){
 const number=String(phone).replace(/[\s()-]/g,'');
 if(!/^\+[1-9]\d{7,14}$/.test(number))throw new Error('Contacto internacional inválido.');
 if(channel==='whatsapp')return 'https://wa.me/'+number.slice(1);
 if(channel==='phone')return 'tel:'+number;
 throw new Error('Canal inválido.');
}
function check(result){if(result.error)throw new Error(result.error.message);return result.data;}
export async function setModuleEnabled(client,organizationId,moduleKey,enabled){
 if(!MODULES.includes(moduleKey)||typeof enabled!=='boolean')throw new Error('Módulo inválido.');
 const {user}=check(await client.auth.getUser());
 if(!user)throw new Error('Sessão necessária.');
 return check(await client.from('cn_module_access').upsert({organization_id:organizationId,module_key:moduleKey,enabled,changed_by:user.id},{onConflict:'organization_id,module_key'}).select('module_key,enabled,changed_at').single());
}
export async function moduleAccess(client,organizationId){
 return check(await client.from('cn_module_access').select('module_key,enabled').eq('organization_id',organizationId));
}
export async function listPeople(client,organizationId){
 return check(await client.from('cn_welcome_people').select('*').eq('organization_id',organizationId).order('created_at',{ascending:false}));
}
export async function listHistory(client,organizationId,personId){
 return check(await client.from('cn_welcome_events').select('actor_name,actor_id,created_at,channel,kind,outcome,note').eq('organization_id',organizationId).eq('person_id',personId).order('created_at',{ascending:false}));
}
export async function recordAttempt(client,person,channel){
 const url=contactUrl(person.phone,channel);
 if(person.consent_withdrawn_at||person.status==='no_contact')throw new Error('Contacto não autorizado.');
 // Database RLS rechecks the current permission and consent. The client never supplies author or timestamp.
 check(await client.from('cn_welcome_events').insert({organization_id:person.organization_id,person_id:person.id,channel,kind:'attempt'}));
 return url;
}
export async function openContact(client,person,channel,navigate=url=>location.assign(url)){
 const url=await recordAttempt(client,person,channel);
 navigate(url);
}
export async function reportOutcome(client,person,channel,outcome,note=''){
 if(!['whatsapp','phone','in_person'].includes(channel)||!['spoken','no_answer','waiting','scheduled','declined'].includes(outcome))throw new Error('Resultado inválido.');
 return check(await client.from('cn_welcome_events').insert({organization_id:person.organization_id,person_id:person.id,channel,kind:'reported_outcome',outcome,note:note.trim()||null}));
}
