export function validateEnquiry(data){
 if(!data||typeof data!=='object'||Array.isArray(data))throw Error('Invalid request');
 const clean=(key,max,required=false)=>{const value=data[key];if(value===undefined&&!required)return '';if(typeof value!=='string')throw Error('Invalid field');const text=value.trim();if((required&&!text)||text.length>max||text.includes('\0'))throw Error('Invalid field');return text;};
 const name=clean('name',160,true),company=clean('company',160),email=clean('email',254,true),subject=clean('subject',160,true),message=clean('message',5000,true),website=clean('website',200);
 if(/[\r\n]/.test(email+name+subject)||!/^\S+@[^\s@]+\.[^\s@]+$/.test(email)||message.length<10)throw Error('Invalid field');
 const language=['en','nl','de','es','ar'].includes(data.language)?data.language:'en';
 return {name,company,email,subject,message,language,spam:!!website};
}
