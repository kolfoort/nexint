export async function prepareSocialImage(file){
 if(!file||!['image/jpeg','image/png','image/webp'].includes(file.type)||file.size>10*1048576)throw Error('Choose a JPEG, PNG or WebP of at most 10 MB.');
 const bitmap=await createImageBitmap(file);
 try{
  const ratio=bitmap.width/bitmap.height;if(bitmap.width<320||bitmap.width>12000||bitmap.height>12000||ratio<.8||ratio>1.91)throw Error('Choose a photo between 4:5 and 1.91:1, at least 320 pixels wide.');
  const scale=Math.min(1,1440/bitmap.width),canvas=document.createElement('canvas');canvas.width=Math.round(bitmap.width*scale);canvas.height=Math.round(bitmap.height*scale);const ctx=canvas.getContext('2d');ctx.fillStyle='#fff';ctx.fillRect(0,0,canvas.width,canvas.height);ctx.drawImage(bitmap,0,0,canvas.width,canvas.height);
  const result=canvas.toDataURL('image/jpeg',.9).split(',')[1];if(result.length>5592410)throw Error('The prepared JPEG exceeds 4 MB.');return result;
 }finally{bitmap.close();}
}
