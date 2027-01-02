#import "SGLyricsTiming.h"
#import "Shared/ModelDownload/SGModelStore.h"
#import "Core/SGCore.h"

static const SGModelFile files[] = {
    {@"model/parts.json", 163, "37ddd6d47381c50e288f51b4674a4c2ce4076bb5148022a4ce202ab7142881c6"},
    {@"model/part0_front.mlmodelc/analytics/coremldata.bin", 243, "16a9648ef962e47841e51077f64aa81a52f5d861b6307827c037ae54b05ef31f"},
    {@"model/part0_front.mlmodelc/coremldata.bin", 391, "b92ef260cbc3d6f17d78b139debea98aa461575e5b02a85b8a860c89f6b15b7a"},
    {@"model/part0_front.mlmodelc/metadata.json", 1873, "26bd36ccdb1a74b0c5ccba8a8b932703195e69da51f205a7aae95706c0704deb"},
    {@"model/part0_front.mlmodelc/model.mil", 31581, "d9788879777036e10ba6a0da3b0c6538644207e246909ee33f9133013f286c75"},
    {@"model/part1_layers0.mlmodelc/analytics/coremldata.bin", 243, "f8a1b5fe2f61d2336c2c4f0bf9f6d985fdf08c294a7316d87d58975a1ce32675"},
    {@"model/part1_layers0.mlmodelc/coremldata.bin", 389, "218b6c1abe0d63ae83be9f862e726b3f0782cbdccb52ba685a9f5983165ce472"},
    {@"model/part1_layers0.mlmodelc/metadata.json", 1904, "8ff9eccdcf46c99a48487b009b0421feedd0e85e1f8a4ad10946819750751808"},
    {@"model/part1_layers0.mlmodelc/model.mil", 103017, "d3a9abc6fcc542cf791b3e401771685ffa4126beb2402af1561d33b8b917ff30"},
    {@"model/part2_layers6.mlmodelc/analytics/coremldata.bin", 243, "82c05fa29de64bd102dfc186951b1b8d8ac0707f1ab5b8d59c7fe7de50e91e33"},
    {@"model/part2_layers6.mlmodelc/coremldata.bin", 389, "4bd2e363410dbeb783c09f3edba693f958afa98150d67ba9def13f8f2e5f8191"},
    {@"model/part2_layers6.mlmodelc/metadata.json", 2015, "bb69a08f68d4f3802694bb9f70e900cf6799736549a68fd5b07701be1fb8f366"},
    {@"model/part2_layers6.mlmodelc/model.mil", 114093, "2dbe666c1cc945bbd6b0dc5339d77876eaaece9a975425dbe5e121a3c1f0d883"},
    {@"model/part3_layers12.mlmodelc/analytics/coremldata.bin", 243, "65ef9b96f99ef7adfbab89bd090d719f0aa0ee56120c38d26dcbce642dfe0932"},
    {@"model/part3_layers12.mlmodelc/coremldata.bin", 389, "beae100bd8c535b6acdae9a7541d56523677ef2c927e46efa8c085b816698b0a"},
    {@"model/part3_layers12.mlmodelc/metadata.json", 1989, "35c9f589e6ea312a8af00a7f99a3903e397b445eb6a5d263e9025388807312df"},
    {@"model/part3_layers12.mlmodelc/model.mil", 125172, "6f4246d0af6b93ff722725fc0e3b634606b66b3409611037a8e9dd2fbce87fa1"},
    {@"model/part4_layers18.mlmodelc/analytics/coremldata.bin", 243, "855d5e96381eba4221198328da5f67ee235c13eeb80c417024ae671bd305b0c3"},
    {@"model/part4_layers18.mlmodelc/coremldata.bin", 71361, "1f4242af21cfe8b41afe083e17c548e74b016e2faadb8f8d9f2b792c27f31795"},
    {@"model/part4_layers18.mlmodelc/metadata.json", 93580, "da08b4a17dbd3825b09228deb56f3c3f47959d7403559e4ca35f626f428f3df9"},
    {@"model/part4_layers18.mlmodelc/model.mil", 130284, "d50f8ab478c234bc59d882710a54cb06792392ec368ed364eebee6bddcfe5941"},
    {@"tables.json", 7140535, "10db672e114dc6cf56cf4d1c792a035c57a6e8ecc42690a8b6a4fc1bad0efc22"},
    {@"model/part0_front.mlmodelc/weights/weight.bin", 9868032, "156a76505cad0d75ef723ff1b5df6c585b18e2748c5d288eeb9eb59ccd804705"},
    {@"model/part1_layers0.mlmodelc/weights/weight.bin", 56800192, "35c5dd147a9e0b4c9d61e8fcb0d93e1691f76fa80e865b8259c35cc43ed304d5"},
    {@"model/part2_layers6.mlmodelc/weights/weight.bin", 56800192, "5f957b5069d37d8d8d03d298ca384acadccbae145db552489743617e0b1f95f4"},
    {@"model/part3_layers12.mlmodelc/weights/weight.bin", 56800192, "ae4060d64b9ae1371f1e2b5007bd33923eedadf4f53302c0d169e165af1a2a8c"},
    {@"model/part4_layers18.mlmodelc/weights/weight.bin", 64726496, "e8d5000eabc803f4c40f1b0a93902fd4a13430971236907451918cb7cb70f612"},
};

BOOL SGLyricsTimingSupported(void) {
    if (@available(iOS 17.0, macCatalyst 17.0, macOS 14.0, *)) return YES;
    return NO;
}

NSString *SGLyricsTimingTitle(void) { return SGL(@"lyrics.ai.title", @"AI lyrics sync"); }

SGModelStore *SGLyricsTimingModels(void) {
    static const SGModelFiles model = {
        .folder = @"1", .staging = @"1.partial", .pausedKey = @"spotifyglass.lyricsTiming.paused",
        .files = files, .count = sizeof(files) / sizeof(*files), .supported = SGLyricsTimingSupported
    };
    static SGModelStore *store;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        store = [[SGModelStore alloc] initWithModels:&model count:1
            repo:@"https://huggingface.co/Retrine/retrine-models/resolve/main/LyricsTiming/"
            folder:@"LyricsTiming" key:@"spotifyglass.lyricsTiming.model"];
        store.notification = @"spotifyglass.lyricsTiming.modelChanged";
        store.tag = @"lyricsTiming";
        store.owner = SGLyricsTimingTitle();
        store.noun = @"omniASR-CTC-300M v2";
    });
    return store;
}

__attribute__((constructor)) static void registerTiming(void) {
    SGModelRegister(@"LyricsTiming", SGLyricsTimingModels);
}
