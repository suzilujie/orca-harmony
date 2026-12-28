/**
 * CompressedFrame.test.ets 的向量与辅助函数。
 * 压缩帧向量由本仓库 Node 端 gzipSync + encodeCompressedFrame 生成；
 * 主机封装帧与 E2eeV2Handshake.test.ets 同一组 Alice/Bob 会话（transcript 哈希一致）。
 */

export const TEXT_FRAME_HEX: string = '7a01c40500001f8b080000000000040aab562aa92c4855b2522a492dcacdcc4bccd1cb2f2d29282d51d2514a492c4954b2524a4c4a4e494d4bcfc8cccacec9cdcb2f282c2a2e292d2bafa8ac3230343236313533b7b01c5533aa6654cda89a5135f457a3540b00c882ad4dc4050000';
export const CHINESE_TEXT_FRAME_HEX: string = '7a01340e00001f8b080000000000040aab562aa92c4855b2522a492dcacdcc4bccd1cb2f2d29282d51d2514a492c4954b2527abebbe3f9eaf52ff64d7edabeebd9d6ee17eba78e8a8c8a8c8a8c8a8c8a8c8a8c8a8c8a8c8a8c8a8c8a8c8a8c8a8c0411a55a005ab8d584340e0000';
export const BINARY_FRAME_HEX: string = '7a02000800001f8b080000000000040a6357734d695e74f0c17f39db98ea593b6f7c17330d299eb4f1c27b3e5d9fecae95279eb3a9ba24372d3c70ff9fac4d74d5cc1dd7bf899a04174ddc70fe1daf8e7756e78ae3cf58559c931a17ecbff757c63aaa72c6f66b5f458c830a27ac3ff79647db2bb363f9b1a72cca4e890df3f7ddfd236d1559317ddbd52fc2468105fdebcebee1d6f2cc685f76f409b3926342fdbcbd777e4b5946944fdb7ae5b39061407edfda33afb9343dd2db961e79cca4e8105f3777cfed5f9216e16553b75cfe2468e09fd7bbe6f42b4e0df7b4d625871f312ad8c7d5ced97deba7847958e994cd973e0ae8fbe5f6ac3ef59243dd2db565f1a1870cf276b135b377ddfc216e165a3279d3c50ffc7abe39ddab4ebe18f5ffa8ff47fd3feaff51ff8ffa7f24fa1f0030a1d71b00080000';
export const RANDOM_BINARY_FRAME_HEX: string = '7a02dc0500001f8b080000000000040a01dc0523fa71471d94ec8993c744bcd8cfcb3cc5a66819a8e6caa4e23b69bd418941da1edc4ed83613c682494c19e2740ea94a4f394920c6ae776db8be592551547a3428e1414d180a3571de14f241770bea0537b5dd78a93a16592a906bb244a8f2e6cb5a837eba11f2b0cb3609b3d85e48c5f4325cf848225fc0afc9d53e111e624a80604d4314c0b59687cb950f8f9e79e2ffc8fd789cfd0afbc080d0a0b14e83b7be0bd5741fae367b8aebce2d956336b5cf8efad19c64cf60d4ce95b01bd00b85fe7354e9d2732db74dadebe5e1473794dc9d8ad941ef664964cb5a47473bb30db7af027b26a952a2472b26106ce035d99f0ce46a8235870de78f583b2e2833a562d8170112e65d95f17ab6842dc7e6dc8ff5425b57cfea04d531c766c72f43a77606cb538fc306e7c2b5d21b1c9403f3256eda84b9554787a7cadf9f0be79b6a6b50564994d804f033f2b3ac32de4477d88fe6be9f5e56ecd471d7bef1e9f346bacff0bc1abc1108bb4a9210673e61c121729cdf0283ce8dd540e99c72cd0393db9ad1821808e487d2d5a51db14b1128772d35c1d95c69c1214c4c0f852b83aa44cb3075865334c6f1aa25ad0b9f0e0452d8e93b1d81dde031b038f1229a2be27078476c5d37bb1b8fe24a966ad00fad2b8df125c589e4437c82e41942b3b292d4ba4d3f944a2fe025954db2c976cb7c7a628357c90d34407adb8a5fdd0dd214eaa879c72424496c2ada64d91d2bfcc7b56fd8aa22a48631a4d3609be94141c02a5b05da045fc21817cac7e1608559e857ce28f4c8e7936d7181a0a661e7b9ec0beb27522d91503a637db0a48a1c9936d595aa0fb16e114c5afe80563a97f0f2056f18069653ac2c860a56f8918a7509aadd98d2d8d1b926d7623a856ee8a029910111ce373c8e45f98af1b77065a6ba4bbd291532a743535ec5040af5737fe826b6488309e5aedd3415b9b81d46e29f324f95b1ba89672c693e17bdc6d0468a3da9f6fb03e6c44caec2e5d490c4e212d7a8137c650fdd0870e6ab77d996ad644df053101ed688eadfaaafe1c1785e6ab0e3dd502dd05d3fead4f80e275e6cd0cfa49799514fb21040e54db9a9fa0eff3816290409659f294f21365ca7c03b243addfa6e95e7fa15488bf93340e2aa2ae45a3170f2665a1e18e59d385253d2ba06b2b467e13618516fb3e9277dc7ea412fc72b6de06a4877bc38657a1fb0e9e9ac3cfd5c2dd5c31c2e76576d5842869e8e7451d1c90a208bb431c6fa076f380aa4930d26725cb5cefdec79ddcaeb36987b7ad976a8de99b277e9f7910127777364ce1c9ca863a4c0532c8850ca59b2876ef1fc33727e6d447e77321605725e7e67066196c6814a48a84fbc9d5125b2c3def0f2e02181529940f5ae610ce5a482225316ecc44f5dc0756c4d9c56e7eda44390f355ad8002093579a24a0e1b03d70fcc71769b65977f319d7325d2361d8316e9376b0d1233edd61b48a901aa32d5a68aac0d425aaede55f86610bcabf8b7ce13f6f839d09e9c9bf5d656e02be8d45ea5fd88b1c75b3358965e360cde3898e42568d62a52fb6efb1d862aa036df2daf359ebfe14456d8b28e936ebb66937ecf38c5dcd73003bb6eac8efc3b62cd371251c58aca695724dcf93d90c0dcc3c2086345e239016cdc6cb927a4a9486b4afe12abc163cd166f4eef947414d87eba06bf1fc1475eef276f5d89fae18071beec8f883da4094b117e87cff2aef17dc041648d4ff9df44f6ecb0ecd6dba198eb53e194d486b4ae62e7da28e287c1782b326ac666481b22a05dc989119044962aac2008600067f7bbfe00d51d96de275350e801dd2cab437d39c29682f70124d16e6419b80bbade733d11107ad4e0429014f7788c9c275ee6f9b14b01096ffa3a11c402b59e451be21c240fd13760813bf5af614c90262b3115aee266bd27d0bd0e59fa2db19f656012520cfabaf69cab6c27f5f3014161b803d292890cc15eb0dd3b39fa3d61764598b23dce533a4b37f0786d5be610bad23e359343edd45b6cf481f7f23a2204ea245edb23fac34639f9baff5b382becd73bef1d6a58f9814ace446bef9f7cc9a5316c1ed3a82a44090004e4cbee29b11f741767d846c8331b8bb5dc050000';
export const SMALL_TEXT_FRAME_HEX: string = '7a01250000001f8b080000000000020aab56cacf56b22a292a4dd5512a4a2d2ecd2951b2aa562acf2fca2e294a4d2d56b28a8eadad05002adb529e25000000';
export const STORED_TEXT_FRAME_HEX: string = '7a01050100001f8b080000000000040a010501fafe73746f72656420626c6f636b207061796c6f61642073746f7265642d646174612d73746f7265642d646174612d73746f7265642d646174612d73746f7265642d646174612d73746f7265642d646174612d73746f7265642d646174612d73746f7265642d646174612d73746f7265642d646174612d73746f7265642d646174612d73746f7265642d646174612d73746f7265642d646174612d73746f7265642d646174612d73746f7265642d646174612d73746f7265642d646174612d73746f7265642d646174612d73746f7265642d646174612d73746f7265642d646174612d73746f7265642d646174612d73746f7265642d646174612d73746f7265642d646174612d29d0b20505010000';
export const EMPTY_TEXT_FRAME_HEX: string = '7a01000000001f8b080000000000040a03000000000000000000';
export const HOST_READY_JSON: string = '{"type":"e2ee_ready","v":2,"desktopPublicKeyB64":"3p7bfXt9wbTTW2HC7OQ1Nz+DQ8hbeGdNrfx+FG+IK08=","clientNonceB64":"AgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgI=","desktopNonceB64":"BAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQ=","selection":{"framing":2,"payloadKinds":["text","binary"],"cipher":"aes-256-gcm"},"context":{"protocol":"orca-mobile-e2ee","initiator":"mobile","responder":"desktop","transport":"direct"}}';
export const HOST_AUTH_ACK_B64: string = 'bp8CAgAAAAAAAAAA1+W7E+ifRauOLSU14w/CenwY7OnHiqxQ+W7hF5iBclCVo2cKDDAogt8/RX7KcL0/gYHSDkNgwt8OchDDw3mMiYD53E3tuWvNrT7v7yWP5i5mtfpLpujUz9E4JfC1lSslv9/RgTR2MkpBfu86O+tA47rV+rnK7A==';
export const HOST_SEALED_TEXT_COMPRESSED_HEX: string = '6e9f02030000000000000001b5a680882ec407f9485f36fa08cda95068a4b9a72832ee7268809b0338252320350709e256d4a494dbc79e2cc2b20e194a0eee5fd314853fa4e91aa38fae017ceb3eb5c85793f7a5acd576fb5ba9dfa4501b9c9c07968567adc4c0b0e441f96de9411c5b3cbb5e872d2d05eab4ee4a50527659d8e81d74e7c898b300982e4e';
export const HOST_SEALED_BINARY_COMPRESSED_HEX: string = '6e9f0203000000000000000272b8ffcaa9e1b912a52dbba22bab5e19c287e3a6a5c54b66977aa9a21bc72a31dca4071dd4044f8fec424cc10588124022fd398dc76925d54a98911b8bba8c7d2ddaf6c282b268d07fd7e143fce8d1a723d515cf2a11a9879e1f90e0453069862848919929fbf20c0693cfbe436ae9372db592b1a34b531dcb2efba1648600e7ba97b31dbc478f6fc8fd1bb84fa554373c2242291f806e1f427201ecce76cef341ecb1479b25e27cf29945377ef73c097d6eb2c637c8fff0fa15f35bc23f8a9d583c674d3313f8b48e39bd9f6ebba6d8a3bf3a8de526ae1d35aad509e8411de20c5ba26bc6e21dfdd192130358c70d4703d0c02216dc2bb4e7ad4267d89e9d39b0093d7a1db49a82b74331359edc5cd5f8a54c582e9c3388376c8023e8ff421e1829bf1664bdb46239290cd18261818cccb122778be62a095a7eac4f5ec13ffb580f8c261c8feab4e6';

export const ALICE_PRIVATE_HEX: string = '77076d0a7318a57d3c16c17251b26645df4c2f87ebc0992ab177fba51db92c2a';
export const ALICE_PUBLIC_HEX: string = '8520f0098930a754748b7ddcb43ef75a0dbf3a0d26381af4eba4a98eaa9b4e6a';
export const BOB_PUBLIC_B64: string = '3p7bfXt9wbTTW2HC7OQ1Nz+DQ8hbeGdNrfx+FG+IK08=';

export function textPayload(): string {
  return '{"type":"terminal.output","data":"' + 'abcdefghijklmnopqrstuvwxyz0123456789'.repeat(40) + '"}';
}

export function chinesePayload(): string {
  return '{"type":"terminal.output","data":"' + '终端输出测试'.repeat(200) + '"}';
}

export function smallTextPayload(): string {
  return '{"ok":true,"result":{"worktrees":[]}}';
}

export function storedTextPayload(): string {
  return 'stored block payload ' + 'stored-data-'.repeat(20);
}

export function binaryPayload(): Uint8Array {
  const out = new Uint8Array(2048);
  for (let i = 0; i < out.length; i++) {
    out[i] = (i * 31 + 7) & 0xff;
  }
  return out;
}

export function randomishPayload(): Uint8Array {
  const out = new Uint8Array(1500);
  let x = 0x12345678;
  for (let i = 0; i < out.length; i++) {
    x = (Math.imul(x, 1103515245) + 12345) >>> 0;
    out[i] = (x >>> 16) & 0xff;
  }
  return out;
}

export function hexToBytes(hex: string): Uint8Array {
  const out = new Uint8Array(hex.length / 2);
  for (let i = 0; i < out.length; i++) {
    out[i] = parseInt(hex.substring(i * 2, i * 2 + 2), 16);
  }
  return out;
}

export function repeatByte(byte: number, length: number): Uint8Array {
  const out = new Uint8Array(length);
  out.fill(byte);
  return out;
}

export function bytesToArrayBuffer(bytes: Uint8Array): ArrayBuffer {
  const copy = new Uint8Array(bytes.length);
  copy.set(bytes);
  return copy.buffer;
}

export function copyOf(bytes: Uint8Array): Uint8Array {
  const copy = new Uint8Array(bytes.length);
  copy.set(bytes);
  return copy;
}

export function bytesEqual(left: Uint8Array, right: Uint8Array): boolean {
  if (left.length !== right.length) {
    return false;
  }
  for (let i = 0; i < left.length; i++) {
    if (left[i] !== right[i]) {
      return false;
    }
  }
  return true;
}

export function setClaimLength(frame: Uint8Array, length: number): void {
  frame[2] = length & 0xff;
  frame[3] = (length >>> 8) & 0xff;
  frame[4] = (length >>> 16) & 0xff;
  frame[5] = (length >>> 24) & 0xff;
}

export function errorMessageOf(action: () => void): string {
  try {
    action();
  } catch (error) {
    return (error as Error).message;
  }
  return '';
}
