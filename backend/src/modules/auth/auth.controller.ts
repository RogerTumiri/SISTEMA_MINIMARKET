import { Request, Response, NextFunction } from 'express';
import { AuthService } from './auth.service';
import { AuthRequest } from '@shared/middleware/authenticate.middleware';
import { successResponse } from '@shared/utils/AppError';
import { AppError } from '@shared/utils/AppError';
import Joi from 'joi';
import { RESET_REQUEST_MESSAGE } from './password-reset';

const svc = new AuthService();

const passwordSchema = Joi.string().min(8).max(72)
  .pattern(/[A-Z]/, 'uppercase')
  .pattern(/[a-z]/, 'lowercase')
  .pattern(/[0-9]/, 'number')
  .required();

export class AuthController {
  branches = async (req: AuthRequest,res:Response,next:NextFunction) => {
    try { return successResponse(res,await svc.branches(req.user!.id)); } catch(err) { next(err); }
  };
  switchBranch = async(req:AuthRequest,res:Response,next:NextFunction)=>{
    try{
      const {value,error}=Joi.object({sucursalId:Joi.string().uuid().required()}).validate(req.body);
      if(error)throw new AppError('VALIDACION','Selecciona una sucursal válida',400);
      return successResponse(res,await svc.switchBranch(req.user!.id,req.user!.sessionId,value.sucursalId));
    }catch(e){next(e);}
  };
  verifyMfa = async (req: Request, res: Response, next: NextFunction) => {
    try {
      const {error,value}=Joi.object({challengeToken:Joi.string().max(128).required(),code:Joi.string().trim().max(40).required()}).validate(req.body);
      if(error) throw new AppError('VALIDACION',error.message,400);
      return successResponse(res,await svc.verifyMfa(value.challengeToken,value.code),'Segundo factor validado');
    } catch(err) {next(err);}
  };
  login = async (req: Request, res: Response, next: NextFunction) => {
    try {
      const { error, value } = Joi.object({
        username: Joi.string().max(150).required(),
        password: Joi.string().max(256).required(),
        sucursalId: Joi.string().uuid().optional(),
      }).validate(req.body);
      if (error) throw new AppError('VALIDACION', error.message, 400);

      const data = await svc.login(value.username, value.password, value.sucursalId);
      return successResponse(res, data, 'Sesión iniciada', 200);
    } catch (err) { next(err); }
  };

  logout = async (req: AuthRequest, res: Response, next: NextFunction) => {
    try {
      const token = req.headers.authorization!.split(' ')[1];
      await svc.logout(token, req.user!.id, req.user!.sessionId);
      return successResponse(res, null, 'Sesión cerrada exitosamente');
    } catch (err) { next(err); }
  };

  refresh = async (req: Request, res: Response, next: NextFunction) => {
    try {
      const { error, value } = Joi.object({
        refreshToken: Joi.string().required(),
      }).validate(req.body);
      if (error) throw new AppError('VALIDACION', error.message, 400);

      const data = await svc.refresh(value.refreshToken);
      return successResponse(res, data, 'Token renovado');
    } catch (err) { next(err); }
  };

  forgotPassword = async (req: Request, res: Response, next: NextFunction) => {
    try {
      const { error, value } = Joi.object({
        email: Joi.string().trim().lowercase().email().required(),
      }).validate(req.body);
      if (error) throw new AppError('VALIDACION', error.message, 400);

      await svc.forgotPassword(value.email);
      return successResponse(res, null, RESET_REQUEST_MESSAGE);
    } catch (err) { next(err); }
  };

  resetPassword = async (req: Request, res: Response, next: NextFunction) => {
    try {
      const { error, value } = Joi.object({
        email:       Joi.string().trim().lowercase().email().required(),
        code:        Joi.string().trim().pattern(/^\d{6}$/).required()
          .messages({ 'string.pattern.base': 'El código tiene 6 dígitos' }),
        newPassword: passwordSchema.messages({
          'string.min': 'La contraseña debe tener al menos 8 caracteres',
          'string.max': 'La contraseña admite como máximo 72 caracteres',
          'string.pattern.name': 'La contraseña debe incluir mayúsculas, minúsculas y números',
        }),
      }).validate(req.body);
      if (error) throw new AppError('VALIDACION', error.message, 400);

      await svc.resetPassword(value.email, value.code, value.newPassword);
      return successResponse(res, null, 'Contraseña actualizada exitosamente');
    } catch (err) { next(err); }
  };

  me = async (req: AuthRequest, res: Response, next: NextFunction) => {
    try {
      const data = await svc.me(req.user!.id, req.user!.sucursalId);
      return successResponse(res, data);
    } catch (err) { next(err); }
  };

  changePassword = async (req: AuthRequest, res: Response, next: NextFunction) => {
    try {
      const { error, value } = Joi.object({
        currentPassword: Joi.string().required(),
        newPassword:     passwordSchema,
      }).validate(req.body);
      if (error) throw new AppError('VALIDACION', error.message, 400);

      await svc.changePassword(req.user!.id, value.currentPassword, value.newPassword);
      return successResponse(res, null, 'Contraseña actualizada');
    } catch (err) { next(err); }
  };
}
