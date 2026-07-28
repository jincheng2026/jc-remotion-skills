import React from 'react';
import { spring, useCurrentFrame, useVideoConfig } from 'remotion';
import './fonts';
import { useEnter } from './motion';
import { COLOR, FONT, SAFE, SIZE, type SemanticColor } from './tokens';

export type HeroSegment = {
 t: string;
 color?: SemanticColor; // 高亮词（一句最多一个）
 strike?: boolean; // 红色删除线（引用否定）
 dim?: boolean; // 灰化（被否定的词本体）
};

// kicker 双色分段：EN 用语义色、CN 白色同行（不传 color 默认白）。
export type KickerSegment = {
 t: string;
 color?: SemanticColor;
};

// 段落/章节 hero 大字：三明治结构 —— 英文 kicker（先行入场）+ 中文大字（主拍）
// + 可选中文小字补充行 / 英文回声行（后拍 +8 帧）。
// kicker 兼容 string（灰色现状）或 {t,color?}[] 分段双色。
// 参考 refs/02-hero大字/。锚定左侧信息区，位于侧标下方。
export const HeroText: React.FC<{
 kicker?: string | KickerSegment[];
 segments: HeroSegment[];
 size?: 'h1' | 'h2';
 top?: number; // 距顶 px，默认在侧标下方
 enterAt?: number;
 kickerEnterAt?: number; // kicker 先行入场帧，默认 enterAt - 10（不早于 0）
 echo?: string; // 底部英文回声行（大写、宽字距、灰色）
 zhSub?: string; // 中文小字补充行（主行下方）
}> = ({
 kicker,
 segments,
 size = 'h2',
 top = 200,
 enterAt = 0,
 kickerEnterAt,
 echo,
 zhSub,
}) => {
 const frame = useCurrentFrame;
 const { fps } = useVideoConfig;
 const kickerAt = kickerEnterAt ?? Math.max(0, enterAt - 10);
 const kickerEnter = useEnter(kickerAt, 'up');
 const mainEnter = useEnter(enterAt, 'up');
 const tailEnter = useEnter(enterAt + 8, 'up');
 // 删除线在文字出现后再划过（延迟 8 帧）
 const strikeT = spring({
 frame: frame - enterAt - 8,
 fps,
 config: { damping: 200 },
 durationInFrames: 12,
 });

 return (
 <div
 data-qc="text"
 data-qc-id={`Hero:${segments.map((s) => s.t).join('').slice(0, 8)}`}
 style={{
 position: 'absolute',
 left: SAFE.stackX,
 top,
 textShadow: '0 2px 12px rgba(0,0,0,0.6)',
 }}
 >
 {kicker ? (
 <div
 style={{
 fontFamily: `${FONT.en}, ${FONT.zh}`,
 fontWeight: 800,
 fontSize: SIZE.kicker,
 letterSpacing: '0.34em',
 color: COLOR.greyDim,
 marginBottom: 10,
 opacity: kickerEnter.opacity,
 transform: kickerEnter.transform,
 }}
 >
 {typeof kicker === 'string'
 ? kicker.toUpperCase
 : kicker.map((k, i) => (
 <span
 key={i}
 style={{ color: k.color ? COLOR[k.color] : COLOR.white }}
 >
 {k.t.toUpperCase}
 </span>
 ))}
 </div>
 ) : null}
 <div
 style={{
 whiteSpace: 'nowrap',
 opacity: mainEnter.opacity,
 transform: mainEnter.transform,
 }}
 >
 {segments.map((s, i) => (
 <span
 key={i}
 style={{
 position: 'relative',
 fontFamily: FONT.zh,
 fontWeight: FONT.zhHeavy,
 fontSize: SIZE[size],
 color: s.color ? COLOR[s.color] : s.dim ? COLOR.greyDim : COLOR.white,
 display: 'inline-block',
 }}
 >
 {s.t}
 {s.strike ? (
 <span
 style={{
 position: 'absolute',
 left: '-2%',
 top: '52%',
 height: Math.max(6, SIZE[size] * 0.07),
 width: `${strikeT * 104}%`,
 background: COLOR.red,
 borderRadius: 4,
 }}
 />
 ) : null}
 </span>
 ))}
 </div>
 {zhSub ? (
 <div
 style={{
 fontFamily: FONT.zh,
 fontWeight: FONT.zhMedium,
 fontSize: SIZE.chip,
 color: COLOR.grey,
 marginTop: 10,
 opacity: tailEnter.opacity,
 transform: tailEnter.transform,
 }}
 >
 {zhSub}
 </div>
 ) : null}
 {echo ? (
 <div
 style={{
 fontFamily: FONT.en,
 fontWeight: FONT.enBold,
 fontSize: SIZE.kicker,
 letterSpacing: '0.3em',
 color: COLOR.grey,
 marginTop: 12,
 opacity: tailEnter.opacity,
 transform: tailEnter.transform,
 }}
 >
 {echo.toUpperCase}
 </div>
 ) : null}
 </div>
 );
};
