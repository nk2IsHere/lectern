/// SM4/5 opcode numbers and their fxc names, from the Windows SDK's
/// d3d11TokenizedProgramFormat.hpp [SRC d3d11TokenizedProgramFormat.hpp].
abstract final class DxOp {
  static const add = 0;
  static const and = 1;
  static const breakOp = 2;
  static const breakc = 3;
  static const call = 4;
  static const callc = 5;
  static const caseOp = 6;
  static const continueOp = 7;
  static const continuec = 8;
  static const cut = 9;
  static const defaultOp = 10;
  static const derivRtx = 11;
  static const derivRty = 12;
  static const discard = 13;
  static const div = 14;
  static const dp2 = 15;
  static const dp3 = 16;
  static const dp4 = 17;
  static const elseOp = 18;
  static const emit = 19;
  static const emitthencut = 20;
  static const endif = 21;
  static const endloop = 22;
  static const endswitch = 23;
  static const eq = 24;
  static const exp = 25;
  static const frc = 26;
  static const ftoi = 27;
  static const ftou = 28;
  static const ge = 29;
  static const iadd = 30;
  static const ifOp = 31;
  static const ieq = 32;
  static const ige = 33;
  static const ilt = 34;
  static const imad = 35;
  static const imax = 36;
  static const imin = 37;
  static const imul = 38;
  static const ine = 39;
  static const ineg = 40;
  static const ishl = 41;
  static const ishr = 42;
  static const itof = 43;
  static const label = 44;
  static const ld = 45;
  static const ldMs = 46;
  static const log = 47;
  static const loop = 48;
  static const lt = 49;
  static const mad = 50;
  static const min = 51;
  static const max = 52;
  static const customdata = 53;
  static const mov = 54;
  static const movc = 55;
  static const mul = 56;
  static const ne = 57;
  static const nop = 58;
  static const not = 59;
  static const or = 60;
  static const resinfo = 61;
  static const ret = 62;
  static const retc = 63;
  static const roundNe = 64;
  static const roundNi = 65;
  static const roundPi = 66;
  static const roundZ = 67;
  static const rsq = 68;
  static const sample = 69;
  static const sampleC = 70;
  static const sampleCLz = 71;
  static const sampleL = 72;
  static const sampleD = 73;
  static const sampleB = 74;
  static const sqrt = 75;
  static const switchOp = 76;
  static const sincos = 77;
  static const udiv = 78;
  static const ult = 79;
  static const uge = 80;
  static const umul = 81;
  static const umad = 82;
  static const umax = 83;
  static const umin = 84;
  static const ushr = 85;
  static const utof = 86;
  static const xor = 87;
  static const dclResource = 88;
  static const dclConstantbuffer = 89;
  static const dclSampler = 90;
  static const dclIndexRange = 91;
  static const dclOutputtopology = 92;
  static const dclInputprimitive = 93;
  static const dclMaxout = 94;
  static const dclInput = 95;
  static const dclInputSgv = 96;
  static const dclInputSiv = 97;
  static const dclInputPs = 98;
  static const dclInputPsSgv = 99;
  static const dclInputPsSiv = 100;
  static const dclOutput = 101;
  static const dclOutputSgv = 102;
  static const dclOutputSiv = 103;
  static const dclTemps = 104;
  static const dclIndexableTemp = 105;
  static const dclGlobalFlags = 106;
  static const reserved0 = 107;
  static const lod = 108;
  static const gather4 = 109;
  static const samplePos = 110;
  static const sampleInfo = 111;
  static const reserved1 = 112;
  static const hsDecls = 113;
  static const hsControlPointPhase = 114;
  static const hsForkPhase = 115;
  static const hsJoinPhase = 116;
  static const emitStream = 117;
  static const cutStream = 118;
  static const emitthencutStream = 119;
  static const fcall = 120;
  static const bufinfo = 121;
  static const derivRtxCoarse = 122;
  static const derivRtxFine = 123;
  static const derivRtyCoarse = 124;
  static const derivRtyFine = 125;
  static const gather4C = 126;
  static const gather4Po = 127;
  static const gather4PoC = 128;
  static const rcp = 129;
  static const f32tof16 = 130;
  static const f16tof32 = 131;
  static const uaddc = 132;
  static const usubb = 133;
  static const countbits = 134;
  static const firstbitHi = 135;
  static const firstbitLo = 136;
  static const firstbitShi = 137;
  static const ubfe = 138;
  static const ibfe = 139;
  static const bfi = 140;
  static const bfrev = 141;
  static const swapc = 142;
  static const dclStream = 143;
  static const dclFunctionBody = 144;
  static const dclFunctionTable = 145;
  static const dclInterface = 146;
  static const dclInputControlPointCount = 147;
  static const dclOutputControlPointCount = 148;
  static const dclTessellatorDomain = 149;
  static const dclTessellatorPartitioning = 150;
  static const dclTessellatorOutputPrimitive = 151;
  static const dclHsMaxTessfactor = 152;
  static const dclHsForkPhaseInstanceCount = 153;
  static const dclHsJoinPhaseInstanceCount = 154;
  static const dclThreadGroup = 155;
  static const dclUavTyped = 156;
  static const dclUavRaw = 157;
  static const dclUavStructured = 158;
  static const dclTgsmRaw = 159;
  static const dclTgsmStructured = 160;
  static const dclResourceRaw = 161;
  static const dclResourceStructured = 162;
  static const ldUavTyped = 163;
  static const storeUavTyped = 164;
  static const ldRaw = 165;
  static const storeRaw = 166;
  static const ldStructured = 167;
  static const storeStructured = 168;
  static const atomicAnd = 169;
  static const atomicOr = 170;
  static const atomicXor = 171;
  static const atomicCmpStore = 172;
  static const atomicIadd = 173;
  static const atomicImax = 174;
  static const atomicImin = 175;
  static const atomicUmax = 176;
  static const atomicUmin = 177;
  static const immAtomicAlloc = 178;
  static const immAtomicConsume = 179;
  static const immAtomicIadd = 180;
  static const immAtomicAnd = 181;
  static const immAtomicOr = 182;
  static const immAtomicXor = 183;
  static const immAtomicExch = 184;
  static const immAtomicCmpExch = 185;
  static const immAtomicImax = 186;
  static const immAtomicImin = 187;
  static const immAtomicUmax = 188;
  static const immAtomicUmin = 189;
  static const sync = 190;
  static const dadd = 191;
  static const dmax = 192;
  static const dmin = 193;
  static const dmul = 194;
  static const deq = 195;
  static const dge = 196;
  static const dlt = 197;
  static const dne = 198;
  static const dmov = 199;
  static const dmovc = 200;
  static const dtof = 201;
  static const ftod = 202;
  static const evalSnapped = 203;
  static const evalSampleIndex = 204;
  static const evalCentroid = 205;
  static const dclGsInstanceCount = 206;
}

/// The fxc name of opcode [op], for messages and listings.
String dxOpName(int op) => op < _names.length ? _names[op] : 'op$op';

const _names = <String>[
  'add',
  'and',
  'break',
  'breakc',
  'call',
  'callc',
  'case',
  'continue',
  'continuec',
  'cut',
  'default',
  'deriv_rtx',
  'deriv_rty',
  'discard',
  'div',
  'dp2',
  'dp3',
  'dp4',
  'else',
  'emit',
  'emitthencut',
  'endif',
  'endloop',
  'endswitch',
  'eq',
  'exp',
  'frc',
  'ftoi',
  'ftou',
  'ge',
  'iadd',
  'if',
  'ieq',
  'ige',
  'ilt',
  'imad',
  'imax',
  'imin',
  'imul',
  'ine',
  'ineg',
  'ishl',
  'ishr',
  'itof',
  'label',
  'ld',
  'ld_ms',
  'log',
  'loop',
  'lt',
  'mad',
  'min',
  'max',
  'customdata',
  'mov',
  'movc',
  'mul',
  'ne',
  'nop',
  'not',
  'or',
  'resinfo',
  'ret',
  'retc',
  'round_ne',
  'round_ni',
  'round_pi',
  'round_z',
  'rsq',
  'sample',
  'sample_c',
  'sample_c_lz',
  'sample_l',
  'sample_d',
  'sample_b',
  'sqrt',
  'switch',
  'sincos',
  'udiv',
  'ult',
  'uge',
  'umul',
  'umad',
  'umax',
  'umin',
  'ushr',
  'utof',
  'xor',
  'dcl_resource',
  'dcl_constantbuffer',
  'dcl_sampler',
  'dcl_index_range',
  'dcl_outputtopology',
  'dcl_inputprimitive',
  'dcl_maxout',
  'dcl_input',
  'dcl_input_sgv',
  'dcl_input_siv',
  'dcl_input_ps',
  'dcl_input_ps_sgv',
  'dcl_input_ps_siv',
  'dcl_output',
  'dcl_output_sgv',
  'dcl_output_siv',
  'dcl_temps',
  'dcl_indexableTemp',
  'dcl_globalFlags',
  'reserved0',
  'lod',
  'gather4',
  'sample_pos',
  'sample_info',
  'reserved1',
  'hs_decls',
  'hs_control_point_phase',
  'hs_fork_phase',
  'hs_join_phase',
  'emit_stream',
  'cut_stream',
  'emitthencut_stream',
  'fcall',
  'bufinfo',
  'deriv_rtx_coarse',
  'deriv_rtx_fine',
  'deriv_rty_coarse',
  'deriv_rty_fine',
  'gather4_c',
  'gather4_po',
  'gather4_po_c',
  'rcp',
  'f32tof16',
  'f16tof32',
  'uaddc',
  'usubb',
  'countbits',
  'firstbit_hi',
  'firstbit_lo',
  'firstbit_shi',
  'ubfe',
  'ibfe',
  'bfi',
  'bfrev',
  'swapc',
  'dcl_stream',
  'dcl_function_body',
  'dcl_function_table',
  'dcl_interface',
  'dcl_input_control_point_count',
  'dcl_output_control_point_count',
  'dcl_tessellator_domain',
  'dcl_tessellator_partitioning',
  'dcl_tessellator_output_primitive',
  'dcl_hs_max_tessfactor',
  'dcl_hs_fork_phase_instance_count',
  'dcl_hs_join_phase_instance_count',
  'dcl_thread_group',
  'dcl_uav_typed',
  'dcl_uav_raw',
  'dcl_uav_structured',
  'dcl_tgsm_raw',
  'dcl_tgsm_structured',
  'dcl_resource_raw',
  'dcl_resource_structured',
  'ld_uav_typed',
  'store_uav_typed',
  'ld_raw',
  'store_raw',
  'ld_structured',
  'store_structured',
  'atomic_and',
  'atomic_or',
  'atomic_xor',
  'atomic_cmp_store',
  'atomic_iadd',
  'atomic_imax',
  'atomic_imin',
  'atomic_umax',
  'atomic_umin',
  'imm_atomic_alloc',
  'imm_atomic_consume',
  'imm_atomic_iadd',
  'imm_atomic_and',
  'imm_atomic_or',
  'imm_atomic_xor',
  'imm_atomic_exch',
  'imm_atomic_cmp_exch',
  'imm_atomic_imax',
  'imm_atomic_imin',
  'imm_atomic_umax',
  'imm_atomic_umin',
  'sync',
  'dadd',
  'dmax',
  'dmin',
  'dmul',
  'deq',
  'dge',
  'dlt',
  'dne',
  'dmov',
  'dmovc',
  'dtof',
  'ftod',
  'eval_snapped',
  'eval_sample_index',
  'eval_centroid',
  'dcl_gs_instance_count',
];
