import {Server,Socket} from 'socket.io';
import {sessionUser} from '@shared/middleware/authenticate.middleware';
import {getTokenExpirationSeconds} from '@config/jwt';
export function setupWebSocket(io:Server):void {
 io.use(async(socket:Socket,next)=>{
  const token=socket.handshake.auth?.token;
  try{
   if(typeof token!=='string')throw new Error();
   const user=await sessionUser(token);
   if(user.rol==='AUDITOR_GENERAL')throw new Error();
   socket.data.user=user;socket.data.token=token;
   next();
  }catch{next(new Error('Sesión inválida'));}
 });
 io.on('connection',socket=>{
  const user=socket.data.user;
  socket.join(user.empresaId+':'+user.sucursalId);
  // Revalidate before outbound room delivery through the broadcaster.
  const timer=setTimeout(()=>socket.disconnect(true),getTokenExpirationSeconds(socket.data.token)*1000);
  socket.on('disconnect',()=>clearTimeout(timer));
  socket.on('ping',async()=>{
   try{await sessionUser(socket.data.token);socket.emit('pong',{timestamp:new Date().toISOString()});}
   catch{socket.disconnect(true);}
  });
 });
}
export async function emitToBranch(io:Server,room:string,event:string,data:unknown){
 const sockets=await io.in(room).fetchSockets();
 for(const socket of sockets){
  try{await sessionUser(socket.data.token);socket.emit(event,data);}
  catch{socket.disconnect(true);}
 }
}
