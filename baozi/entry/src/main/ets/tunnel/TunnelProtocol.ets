export interface HelloMessage {
  type: 'hello';
  deviceId: string;
  localHost: string;
  localPort: number;
}

export interface HelloAckMessage {
  type: 'helloAck';
  deviceId: string;
  token: string;
  forwardHost: string;
  forwardPort: number;
  dataHost: string;
  dataPort: number;
}

export interface OpenMessage {
  type: 'open';
  channelId: string;
}

export interface PingMessage {
  type: 'ping';
  t: number;
}

export interface PongMessage {
  type: 'pong';
  t: number;
}

export interface CmdBaseMessage {
  type: 'cmd';
  id: string;
}

export interface TapCmdMessage extends CmdBaseMessage {
  action: 'tap';
  x: number;
  y: number;
}

export interface SwipeCmdMessage extends CmdBaseMessage {
  action: 'swipe';
  x1: number;
  y1: number;
  x2: number;
  y2: number;
  speed: number;
}

export interface InputTextCmdMessage extends CmdBaseMessage {
  action: 'inputText';
  x: number;
  y: number;
  text: string;
}

export interface KeyEventCmdMessage extends CmdBaseMessage {
  action: 'keyEvent';
  keyCode: number;
}

export interface ListAppsCmdMessage extends CmdBaseMessage {
  action: 'listApps';
  includeSystemApps: boolean;
}

export interface StartAppCmdMessage extends CmdBaseMessage {
  action: 'startApp';
  bundleName: string;
  abilityName: string;
}

export type CmdMessage =
  | TapCmdMessage
  | SwipeCmdMessage
  | InputTextCmdMessage
  | KeyEventCmdMessage
  | ListAppsCmdMessage
  | StartAppCmdMessage;

export interface CmdResultMessage {
  type: 'cmdResult';
  id: string;
  ok: boolean;
  exitCode: number;
  stdout: string;
  stderr: string;
}

export interface ChannelHelloMessage {
  type: 'channel';
  token: string;
  channelId: string;
}

export type ControlInboundMessage = HelloAckMessage | OpenMessage | PongMessage | CmdResultMessage;

