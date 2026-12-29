#import <UIKit/UIKit.h>
#import <WebKit/WebKit.h>
#import <PhotosUI/PhotosUI.h>
#import <ImageIO/ImageIO.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <objc/message.h>

static NSString *const kMuseSettingsChanged = @"MuseSettingsChanged";

#pragma mark - Settings

@interface MuseSettings : NSObject
+ (instancetype)shared;
- (void)save;
- (void)reset;

@property (nonatomic, assign) CGFloat windowWidth;
@property (nonatomic, assign) CGFloat windowHeight;
@property (nonatomic, assign) CGFloat centerXRatio;
@property (nonatomic, assign) CGFloat centerYRatio;
@property (nonatomic, assign) CGFloat opacity;
@property (nonatomic, assign) CGFloat pageZoom;
@property (nonatomic, assign) NSInteger darkMode; // 0 system, 1 dark, 2 light
@property (nonatomic, assign) BOOL hideWebHeader;
@property (nonatomic, assign) BOOL edgeCollapse;

- (NSData *)iconData;
- (void)saveIconData:(NSData *)data;
- (void)clearIcon;
@end

@implementation MuseSettings

+ (instancetype)shared {
    static MuseSettings *instance;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[MuseSettings alloc] init];
    });
    return instance;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        [self load];
    }
    return self;
}

- (void)load {
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    id v;
    v = [d objectForKey:@"MuseWinW"]; self.windowWidth = v ? [v doubleValue] : 332.0;
    v = [d objectForKey:@"MuseWinH"]; self.windowHeight = v ? [v doubleValue] : 456.0;
    v = [d objectForKey:@"MuseCenterX"]; self.centerXRatio = v ? [v doubleValue] : 0.5;
    v = [d objectForKey:@"MuseCenterY"]; self.centerYRatio = v ? [v doubleValue] : 0.62;
    v = [d objectForKey:@"MuseOpacity"]; self.opacity = v ? [v doubleValue] : 1.0;
    v = [d objectForKey:@"MuseZoom"]; self.pageZoom = v ? [v doubleValue] : 1.0;
    v = [d objectForKey:@"MuseDarkMode"]; self.darkMode = v ? [v integerValue] : 0;
    v = [d objectForKey:@"MuseHideHeader"]; self.hideWebHeader = v ? [v boolValue] : NO;
    v = [d objectForKey:@"MuseEdgeCollapse"]; self.edgeCollapse = v ? [v boolValue] : YES;
}

- (void)save {
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    [d setDouble:self.windowWidth forKey:@"MuseWinW"];
    [d setDouble:self.windowHeight forKey:@"MuseWinH"];
    [d setDouble:self.centerXRatio forKey:@"MuseCenterX"];
    [d setDouble:self.centerYRatio forKey:@"MuseCenterY"];
    [d setDouble:self.opacity forKey:@"MuseOpacity"];
    [d setDouble:self.pageZoom forKey:@"MuseZoom"];
    [d setInteger:self.darkMode forKey:@"MuseDarkMode"];
    [d setBool:self.hideWebHeader forKey:@"MuseHideHeader"];
    [d setBool:self.edgeCollapse forKey:@"MuseEdgeCollapse"];
    [d synchronize];
    [[NSNotificationCenter defaultCenter] postNotificationName:kMuseSettingsChanged object:nil];
}

- (void)reset {
    self.windowWidth = 332.0;
    self.windowHeight = 456.0;
    self.centerXRatio = 0.5;
    self.centerYRatio = 0.62;
    self.opacity = 1.0;
    self.pageZoom = 1.0;
    self.darkMode = 0;
    self.hideWebHeader = NO;
    self.edgeCollapse = YES;
    [[NSFileManager defaultManager] removeItemAtPath:[self iconPath] error:nil];
    [self save];
}

- (NSString *)iconPath {
    NSString *library = [NSSearchPathForDirectoriesInDomains(NSLibraryDirectory, NSUserDomainMask, YES) firstObject];
    NSString *dir = [library stringByAppendingPathComponent:@"MusePlugin"];
    [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
    return [dir stringByAppendingPathComponent:@"icon"];
}

- (NSData *)iconData {
    return [NSData dataWithContentsOfFile:[self iconPath]];
}

- (void)saveIconData:(NSData *)data {
    if (data.length == 0) {
        [self clearIcon];
        return;
    }
    [data writeToFile:[self iconPath] atomically:YES];
    [[NSNotificationCenter defaultCenter] postNotificationName:kMuseSettingsChanged object:nil];
}

- (void)clearIcon {
    [[NSFileManager defaultManager] removeItemAtPath:[self iconPath] error:nil];
    [[NSNotificationCenter defaultCenter] postNotificationName:kMuseSettingsChanged object:nil];
}

@end

static NSTimeInterval MuseGIFDelay(CGImageSourceRef source, size_t index) {
    NSDictionary *properties = CFBridgingRelease(CGImageSourceCopyPropertiesAtIndex(source, index, NULL));
    NSDictionary *gif = properties[(__bridge NSString *)kCGImagePropertyGIFDictionary];
    if (!gif) {
        return 0.1;
    }
    NSNumber *delay = gif[(__bridge NSString *)kCGImagePropertyGIFUnclampedDelayTime];
    if (!delay || delay.doubleValue <= 0.0) {
        delay = gif[(__bridge NSString *)kCGImagePropertyGIFDelayTime];
    }
    if (!delay || delay.doubleValue <= 0.0) {
        return 0.1;
    }
    return MAX(delay.doubleValue, 0.02);
}

static UIImage *MuseImageFromData(NSData *data) {
    if (data.length == 0) {
        return nil;
    }
    CGImageSourceRef source = CGImageSourceCreateWithData((__bridge CFDataRef)data, NULL);
    if (!source) {
        return [UIImage imageWithData:data];
    }
    size_t count = CGImageSourceGetCount(source);
    if (count <= 1) {
        UIImage *image = [UIImage imageWithData:data];
        CFRelease(source);
        return image;
    }
    NSMutableArray<UIImage *> *frames = [NSMutableArray array];
    NSTimeInterval total = 0;
    for (size_t i = 0; i < count; i++) {
        CGImageRef cgImage = CGImageSourceCreateImageAtIndex(source, i, NULL);
        if (!cgImage) {
            continue;
        }
        [frames addObject:[UIImage imageWithCGImage:cgImage]];
        CGImageRelease(cgImage);
        total += MuseGIFDelay(source, i);
    }
    CFRelease(source);
    if (frames.count == 0) {
        return nil;
    }
    if (total <= 0) {
        total = frames.count * 0.1;
    }
    return [UIImage animatedImageWithImages:frames duration:total];
}

#pragma mark - JS helpers

static NSString *MuseJSString(NSString *text) {
    NSArray *array = @[text ?: @""];
    NSData *data = [NSJSONSerialization dataWithJSONObject:array options:0 error:nil];
    return [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
}

static NSString *MuseInsertTextJS(NSString *text) {
    NSString *payload = MuseJSString(text);
    return [NSString stringWithFormat:
        @"(function(){try{var t=%@[0];"
         "var el=document.querySelector('textarea, [contenteditable=\"true\"], div[role=\"textbox\"], input[type=\"text\"]');"
         "if(!el){return 'none';}"
         "el.focus();"
         "if(el.tagName==='TEXTAREA'||el.tagName==='INPUT'){"
         "var p=el.tagName==='TEXTAREA'?HTMLTextAreaElement.prototype:HTMLInputElement.prototype;"
         "var setter=Object.getOwnPropertyDescriptor(p,'value').set;"
         "setter.call(el,t);"
         "el.dispatchEvent(new Event('input',{bubbles:true}));"
         "el.dispatchEvent(new Event('change',{bubbles:true}));"
         "}else{document.execCommand('insertText',false,t);}"
         "return 'ok';}catch(e){return 'err';}})();",
        payload];
}

static NSString *const kMuseHideHeaderJS =
    @"(function(){var s=document.getElementById('muse-nohead');"
     "if(!s){s=document.createElement('style');s.id='muse-nohead';document.documentElement.appendChild(s);}"
     "s.textContent='header,[role=\"banner\"],nav{display:none !important;}';return 'ok';})();";

static NSString *const kMuseShowHeaderJS =
    @"(function(){var s=document.getElementById('muse-nohead');if(s){s.remove();}return 'ok';})();";

#pragma mark - Fullscreen browser

@interface MuseBrowserViewController : UIViewController <WKNavigationDelegate, WKUIDelegate>
@property (nonatomic, copy) void (^onClose)(void);
@property (nonatomic, strong) WKWebView *webView;
@property (nonatomic, strong) UIView *topBar;
@property (nonatomic, strong) UIProgressView *progressView;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UIButton *closeButton;
@property (nonatomic, strong) UIButton *reloadButton;
@property (nonatomic, strong) UIButton *safariButton;
@end

@implementation MuseBrowserViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor systemBackgroundColor];

    WKWebViewConfiguration *config = [[WKWebViewConfiguration alloc] init];
    config.allowsInlineMediaPlayback = YES;
    config.defaultWebpagePreferences.allowsContentJavaScript = YES;
    config.websiteDataStore = [WKWebsiteDataStore defaultDataStore];
    config.mediaTypesRequiringUserActionForPlayback = WKAudiovisualMediaTypeNone;

    WKWebView *webView = [[WKWebView alloc] initWithFrame:CGRectZero configuration:config];
    webView.navigationDelegate = self;
    webView.UIDelegate = self;
    webView.allowsBackForwardNavigationGestures = YES;

    NSString *version = [[UIDevice currentDevice] systemVersion];
    NSString *osVersion = [version stringByReplacingOccurrencesOfString:@"." withString:@"_"];
    webView.customUserAgent = [NSString stringWithFormat:
        @"Mozilla/5.0 (iPhone; CPU iPhone OS %@ like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/%@ Mobile/15E148 Safari/604.1",
        osVersion, version];

    [webView addObserver:self forKeyPath:@"estimatedProgress" options:NSKeyValueObservingOptionNew context:NULL];
    [webView addObserver:self forKeyPath:@"title" options:NSKeyValueObservingOptionNew context:NULL];
    self.webView = webView;
    [self.view addSubview:webView];

    [self buildTopBar];

    [webView loadRequest:[NSURLRequest requestWithURL:[NSURL URLWithString:@"https://meta.ai/"]]];
}

- (void)dealloc {
    [self.webView removeObserver:self forKeyPath:@"estimatedProgress"];
    [self.webView removeObserver:self forKeyPath:@"title"];
}

- (void)buildTopBar {
    UIView *bar = [[UIView alloc] init];
    bar.backgroundColor = [UIColor secondarySystemBackgroundColor];
    self.topBar = bar;
    [self.view addSubview:bar];

    UIButton *close = [UIButton buttonWithType:UIButtonTypeSystem];
    [close setImage:[UIImage systemImageNamed:@"xmark"] forState:UIControlStateNormal];
    close.tintColor = [UIColor labelColor];
    [close addTarget:self action:@selector(closeTapped) forControlEvents:UIControlEventTouchUpInside];
    self.closeButton = close;
    [self.view addSubview:close];

    UIButton *reload = [UIButton buttonWithType:UIButtonTypeSystem];
    [reload setImage:[UIImage systemImageNamed:@"arrow.clockwise"] forState:UIControlStateNormal];
    reload.tintColor = [UIColor labelColor];
    [reload addTarget:self action:@selector(reloadTapped) forControlEvents:UIControlEventTouchUpInside];
    self.reloadButton = reload;
    [self.view addSubview:reload];

    UIButton *safari = [UIButton buttonWithType:UIButtonTypeSystem];
    [safari setImage:[UIImage systemImageNamed:@"safari"] forState:UIControlStateNormal];
    safari.tintColor = [UIColor labelColor];
    [safari addTarget:self action:@selector(safariTapped) forControlEvents:UIControlEventTouchUpInside];
    self.safariButton = safari;
    [self.view addSubview:safari];

    UILabel *label = [[UILabel alloc] init];
    label.text = @"Muse";
    label.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
    label.textColor = [UIColor labelColor];
    label.textAlignment = NSTextAlignmentCenter;
    self.titleLabel = label;
    [self.view addSubview:label];

    UIProgressView *progress = [[UIProgressView alloc] initWithProgressViewStyle:UIProgressViewStyleBar];
    progress.progressTintColor = [UIColor colorWithRed:0.03 green:0.42 blue:1.0 alpha:1.0];
    progress.hidden = YES;
    self.progressView = progress;
    [self.view addSubview:progress];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];

    CGRect bounds = self.view.bounds;
    CGFloat width = bounds.size.width;
    CGFloat height = bounds.size.height;
    CGFloat top = self.view.safeAreaInsets.top;
    CGFloat barHeight = 48.0;

    self.topBar.frame = CGRectMake(0, 0, width, top + barHeight);

    CGFloat y = top + (barHeight - 36.0) / 2.0;
    self.closeButton.frame = CGRectMake(8, y, 36, 36);
    self.safariButton.frame = CGRectMake(width - 44, y, 36, 36);
    self.reloadButton.frame = CGRectMake(width - 80, y, 36, 36);
    self.titleLabel.frame = CGRectMake(48, top, width - 48 - 88, barHeight);

    self.webView.frame = CGRectMake(0, top + barHeight, width, height - top - barHeight);
    self.progressView.frame = CGRectMake(0, top + barHeight - 2, width, 2);
}

- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object change:(NSDictionary<NSKeyValueChangeKey, id> *)change context:(void *)context {
    if ([keyPath isEqualToString:@"estimatedProgress"]) {
        float progress = (float)self.webView.estimatedProgress;
        self.progressView.progress = progress;
        self.progressView.hidden = (progress >= 1.0f);
    } else if ([keyPath isEqualToString:@"title"]) {
        NSString *title = self.webView.title;
        self.titleLabel.text = title.length > 0 ? title : @"Muse";
    }
}

- (void)closeTapped {
    [self.webView stopLoading];
    __weak typeof(self) weakSelf = self;
    [self dismissViewControllerAnimated:YES completion:^{
        if (weakSelf.onClose) {
            weakSelf.onClose();
        }
    }];
}

- (void)reloadTapped {
    [self.webView reload];
}

- (void)safariTapped {
    NSURL *url = self.webView.URL;
    if (!url) {
        url = [NSURL URLWithString:@"https://meta.ai/"];
    }
    [[UIApplication sharedApplication] openURL:url options:@{} completionHandler:nil];
}

- (WKWebView *)webView:(WKWebView *)webView
    createWebViewWithConfiguration:(WKWebViewConfiguration *)configuration
               forNavigationAction:(WKNavigationAction *)navigationAction
                    windowFeatures:(WKWindowFeatures *)windowFeatures {
    if (navigationAction.targetFrame == nil) {
        [webView loadRequest:navigationAction.request];
    }
    return nil;
}

- (void)webView:(WKWebView *)webView didFinishNavigation:(WKNavigation *)navigation {
    self.progressView.hidden = YES;
}

- (void)webView:(WKWebView *)webView didFailProvisionalNavigation:(WKNavigation *)navigation withError:(NSError *)error {
    self.progressView.hidden = YES;
}

@end

#pragma mark - Floating window

@interface MuseFloatyViewController : UIViewController <WKNavigationDelegate, WKUIDelegate, UIDocumentPickerDelegate>
@property (nonatomic, copy) void (^onClose)(void);
@property (nonatomic, copy) void (^onExpand)(void);
@property (nonatomic, copy) void (^onSettings)(void);
@property (nonatomic, copy) void (^onNewWindow)(void);
@property (nonatomic, strong) WKWebView *webView;
@property (nonatomic, strong) UIView *panel;
@property (nonatomic, strong) UIView *header;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UIButton *closeButton;
@property (nonatomic, strong) UIButton *expandButton;
@property (nonatomic, strong) UIButton *settingsButton;
@property (nonatomic, strong) UIButton *plusButton;
@property (nonatomic, strong) UIScrollView *chipScroll;
@property (nonatomic, strong) UIStackView *chipStack;
@property (nonatomic, strong) UIView *resizeGrip;
@property (nonatomic, strong) UIButton *miniButton;
@property (nonatomic, strong) UILabel *toastLabel;
@property (nonatomic, assign) CGRect panelFrame;
@property (nonatomic, assign) CGSize resizeStartSize;
@property (nonatomic, assign) BOOL didLayout;
@property (nonatomic, assign) BOOL collapsed;
@property (nonatomic, copy) void (^fileCompletion)(NSArray<NSURL *> *);
@end

@implementation MuseFloatyViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor clearColor];
    self.view.opaque = NO;

    [self buildPanel];
    [self buildChips];
    [self buildWebView];
    [self buildMiniButton];

    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(applyAppearance) name:kMuseSettingsChanged object:nil];
    [self applyAppearance];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)buildPanel {
    UIView *panel = [[UIView alloc] init];
    panel.backgroundColor = [UIColor systemBackgroundColor];
    panel.layer.cornerRadius = 24.0;
    panel.layer.masksToBounds = YES;
    panel.layer.borderWidth = 0.5;
    panel.layer.borderColor = [UIColor colorWithWhite:0.5 alpha:0.3].CGColor;
    [self.view addSubview:panel];
    self.panel = panel;

    UIView *header = [[UIView alloc] init];
    header.backgroundColor = [UIColor secondarySystemBackgroundColor];
    [panel addSubview:header];
    self.header = header;

    UILabel *title = [[UILabel alloc] init];
    title.text = @"Muse";
    title.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    title.textColor = [UIColor labelColor];
    title.textAlignment = NSTextAlignmentCenter;
    [header addSubview:title];
    self.titleLabel = title;

    UIButton *close = [UIButton buttonWithType:UIButtonTypeSystem];
    [close setImage:[UIImage systemImageNamed:@"xmark"] forState:UIControlStateNormal];
    close.tintColor = [UIColor labelColor];
    [close addTarget:self action:@selector(closeTapped) forControlEvents:UIControlEventTouchUpInside];
    [header addSubview:close];
    self.closeButton = close;

    UIButton *expand = [UIButton buttonWithType:UIButtonTypeSystem];
    [expand setImage:[UIImage systemImageNamed:@"arrow.up.left.and.arrow.down.right"] forState:UIControlStateNormal];
    expand.tintColor = [UIColor labelColor];
    [expand addTarget:self action:@selector(expandTapped) forControlEvents:UIControlEventTouchUpInside];
    [header addSubview:expand];
    self.expandButton = expand;

    UIButton *settings = [UIButton buttonWithType:UIButtonTypeSystem];
    [settings setImage:[UIImage systemImageNamed:@"gearshape"] forState:UIControlStateNormal];
    settings.tintColor = [UIColor labelColor];
    [settings addTarget:self action:@selector(settingsTapped) forControlEvents:UIControlEventTouchUpInside];
    [header addSubview:settings];
    self.settingsButton = settings;

    UIButton *plusButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [plusButton setImage:[UIImage systemImageNamed:@"plus"] forState:UIControlStateNormal];
    plusButton.tintColor = [UIColor labelColor];
    [plusButton addTarget:self action:@selector(newTapped) forControlEvents:UIControlEventTouchUpInside];
    [header addSubview:plusButton];
    self.plusButton = plusButton;

    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handleHeaderPan:)];
    [header addGestureRecognizer:pan];

    UIView *grip = [[UIView alloc] init];
    grip.backgroundColor = [UIColor clearColor];
    [panel addSubview:grip];
    self.resizeGrip = grip;
    UIPanGestureRecognizer *resizePan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handleResize:)];
    [grip addGestureRecognizer:resizePan];

    UIImageView *gripIcon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"arrow.up.left.and.arrow.down.right"]];
    gripIcon.tintColor = [UIColor tertiaryLabelColor];
    gripIcon.contentMode = UIViewContentModeScaleAspectFit;
    gripIcon.frame = CGRectMake(8, 8, 14, 14);
    gripIcon.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleTopMargin;
    [grip addSubview:gripIcon];
}

- (void)buildChips {
    UIScrollView *scroll = [[UIScrollView alloc] init];
    scroll.showsHorizontalScrollIndicator = NO;
    scroll.showsVerticalScrollIndicator = NO;
    scroll.alwaysBounceHorizontal = YES;
    [self.panel addSubview:scroll];
    self.chipScroll = scroll;

    UIStackView *stack = [[UIStackView alloc] init];
    stack.axis = UILayoutConstraintAxisHorizontal;
    stack.spacing = 8.0;
    stack.alignment = UIStackViewAlignmentCenter;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [scroll addSubview:stack];
    self.chipStack = stack;

    NSArray<NSString *> *chips = @[@"读剪贴板", @"翻译成中文", @"总结要点", @"润色一下", @"列出清单", @"写得更正式"];
    for (NSString *chipTitle in chips) {
        UIButton *chip = [UIButton buttonWithType:UIButtonTypeSystem];
        [chip setTitle:chipTitle forState:UIControlStateNormal];
        chip.titleLabel.font = [UIFont systemFontOfSize:12.5 weight:UIFontWeightMedium];
        chip.contentEdgeInsets = UIEdgeInsetsMake(6, 12, 6, 12);
        chip.backgroundColor = [UIColor tertiarySystemFillColor];
        chip.layer.cornerRadius = 15.0;
        chip.clipsToBounds = YES;
        [chip setTitleColor:[UIColor labelColor] forState:UIControlStateNormal];
        [chip addTarget:self action:@selector(chipTapped:) forControlEvents:UIControlEventTouchUpInside];
        [stack addArrangedSubview:chip];
    }

    [NSLayoutConstraint activateConstraints:@[
        [stack.topAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.topAnchor],
        [stack.bottomAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.bottomAnchor],
        [stack.leadingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.leadingAnchor constant:10.0],
        [stack.trailingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.trailingAnchor constant:-10.0],
        [stack.heightAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.heightAnchor]
    ]];
}

- (void)buildWebView {
    WKWebViewConfiguration *config = [[WKWebViewConfiguration alloc] init];
    config.allowsInlineMediaPlayback = YES;
    config.defaultWebpagePreferences.allowsContentJavaScript = YES;
    config.websiteDataStore = [WKWebsiteDataStore defaultDataStore];
    config.mediaTypesRequiringUserActionForPlayback = WKAudiovisualMediaTypeNone;

    WKWebView *webView = [[WKWebView alloc] initWithFrame:CGRectZero configuration:config];
    webView.navigationDelegate = self;
    webView.UIDelegate = self;
    webView.allowsBackForwardNavigationGestures = YES;

    NSString *version = [[UIDevice currentDevice] systemVersion];
    NSString *osVersion = [version stringByReplacingOccurrencesOfString:@"." withString:@"_"];
    webView.customUserAgent = [NSString stringWithFormat:
        @"Mozilla/5.0 (iPhone; CPU iPhone OS %@ like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/%@ Mobile/15E148 Safari/604.1",
        osVersion, version];

    [self.panel addSubview:webView];
    self.webView = webView;
    [webView loadRequest:[NSURLRequest requestWithURL:[NSURL URLWithString:@"https://meta.ai/"]]];
}

- (void)buildMiniButton {
    UIButton *mini = [UIButton buttonWithType:UIButtonTypeCustom];
    mini.frame = CGRectMake(0, 0, 52, 52);
    mini.layer.cornerRadius = 26.0;
    mini.clipsToBounds = YES;
    mini.backgroundColor = [UIColor colorWithWhite:0.08 alpha:0.86];
    [mini setImage:[UIImage systemImageNamed:@"sparkles"] forState:UIControlStateNormal];
    mini.tintColor = [UIColor whiteColor];
    [mini addTarget:self action:@selector(expandFromCollapse) forControlEvents:UIControlEventTouchUpInside];
    mini.hidden = YES;
    [self.view addSubview:mini];
    self.miniButton = mini;
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGRect bounds = self.view.bounds;
    if (!self.didLayout) {
        self.didLayout = YES;
        MuseSettings *settings = [MuseSettings shared];
        CGFloat w = MIN(MAX(settings.windowWidth, 240.0), bounds.size.width - 12.0);
        CGFloat h = MIN(MAX(settings.windowHeight, 260.0), bounds.size.height - 80.0);
        CGFloat cx = bounds.size.width * settings.centerXRatio;
        CGFloat cy = bounds.size.height * settings.centerYRatio;
        self.panelFrame = CGRectMake(cx - w / 2.0, cy - h / 2.0, w, h);
    }
    if (!self.collapsed) {
        [self applyPanelFrame];
    }
    [self layoutMiniButton];
}

- (void)applyPanelFrame {
    CGRect bounds = self.view.bounds;
    CGFloat w = self.panelFrame.size.width;
    CGFloat h = self.panelFrame.size.height;
    CGFloat x = MAX(6.0, MIN(bounds.size.width - w - 6.0, self.panelFrame.origin.x));
    CGFloat y = MAX(40.0, MIN(bounds.size.height - h - 6.0, self.panelFrame.origin.y));
    self.panelFrame = CGRectMake(x, y, w, h);

    self.panel.frame = self.panelFrame;
    self.header.frame = CGRectMake(0, 0, w, 44.0);
    self.closeButton.frame = CGRectMake(4, 5, 34, 34);
    self.expandButton.frame = CGRectMake(w - 40, 5, 34, 34);
    self.settingsButton.frame = CGRectMake(w - 74, 5, 34, 34);
    self.plusButton.frame = CGRectMake(w - 108, 5, 34, 34);
    self.titleLabel.frame = CGRectMake(42, 0, MAX(10.0, w - 42.0 - 112.0), 44.0);

    self.chipScroll.frame = CGRectMake(0, 44.0, w, 38.0);
    self.webView.frame = CGRectMake(0, 82.0, w, h - 82.0);
    self.resizeGrip.frame = CGRectMake(w - 30.0, h - 30.0, 30.0, 30.0);
}

- (void)applyAppearance {
    MuseSettings *settings = [MuseSettings shared];
    if (settings.darkMode == 1) {
        self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    } else if (settings.darkMode == 2) {
        self.overrideUserInterfaceStyle = UIUserInterfaceStyleLight;
    } else {
        self.overrideUserInterfaceStyle = UIUserInterfaceStyleUnspecified;
    }
    self.panel.alpha = MAX(0.45, MIN(1.0, settings.opacity));
    if (self.webView) {
        self.webView.pageZoom = MAX(0.7, MIN(1.5, settings.pageZoom));
    }
    if (self.webView && self.webView.URL) {
        NSString *js = settings.hideWebHeader ? kMuseHideHeaderJS : kMuseShowHeaderJS;
        [self.webView evaluateJavaScript:js completionHandler:nil];
    }
}

#pragma mark interactions

- (void)chipTapped:(UIButton *)sender {
    NSString *title = [sender titleForState:UIControlStateNormal];
    if ([title isEqualToString:@"读剪贴板"]) {
        NSString *clip = [UIPasteboard generalPasteboard].string;
        if (clip.length == 0) {
            [self showToast:@"剪贴板是空的"];
            return;
        }
        if (clip.length > 2000) {
            clip = [clip substringToIndex:2000];
        }
        [self sendPrompt:clip];
        return;
    }
    [self sendPrompt:title];
}

- (void)sendPrompt:(NSString *)text {
    if (text.length == 0) {
        return;
    }
    __weak typeof(self) weakSelf = self;
    [self.webView evaluateJavaScript:MuseInsertTextJS(text) completionHandler:^(id result, NSError *error) {
        BOOL ok = [result isKindOfClass:[NSString class]] && [(NSString *)result isEqualToString:@"ok"];
        if (ok) {
            [weakSelf showToast:@"已填入输入框"];
        } else {
            [UIPasteboard generalPasteboard].string = text;
            [weakSelf showToast:@"已复制，粘贴到输入框即可"];
        }
    }];
}

- (void)showToast:(NSString *)text {
    if (!self.toastLabel) {
        UILabel *label = [[UILabel alloc] init];
        label.font = [UIFont systemFontOfSize:12 weight:UIFontWeightMedium];
        label.textColor = [UIColor whiteColor];
        label.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.78];
        label.textAlignment = NSTextAlignmentCenter;
        label.layer.cornerRadius = 13.0;
        label.layer.masksToBounds = YES;
        label.hidden = YES;
        [self.panel addSubview:label];
        self.toastLabel = label;
    }
    self.toastLabel.text = text;
    CGSize size = [self.toastLabel sizeThatFits:CGSizeMake(self.panel.bounds.size.width - 40.0, 30.0)];
    CGFloat w = size.width + 20.0;
    self.toastLabel.frame = CGRectMake((self.panel.bounds.size.width - w) / 2.0, self.panel.bounds.size.height - 64.0, w, 28.0);
    self.toastLabel.hidden = NO;
    self.toastLabel.alpha = 1.0;
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(hideToast) object:nil];
    [self performSelector:@selector(hideToast) withObject:nil afterDelay:1.6];
}

- (void)hideToast {
    [UIView animateWithDuration:0.3 animations:^{
        self.toastLabel.alpha = 0.0;
    } completion:^(BOOL finished) {
        self.toastLabel.hidden = YES;
    }];
}

- (void)closeTapped {
    if (self.onClose) {
        self.onClose();
    }
}

- (void)expandTapped {
    if (self.onExpand) {
        self.onExpand();
    }
}

- (void)settingsTapped {
    if (self.onSettings) {
        self.onSettings();
    }
}

- (void)newTapped {
    if (self.onNewWindow) {
        self.onNewWindow();
    }
}

- (void)handleHeaderPan:(UIPanGestureRecognizer *)pan {
    CGPoint translation = [pan translationInView:self.view];
    self.panelFrame = CGRectOffset(self.panelFrame, translation.x, translation.y);
    [pan setTranslation:CGPointZero inView:self.view];
    [self applyPanelFrame];
    if (pan.state == UIGestureRecognizerStateEnded || pan.state == UIGestureRecognizerStateCancelled) {
        [self saveFrame];
        if ([MuseSettings shared].edgeCollapse && [self nearEdge]) {
            [self collapse];
        }
    }
}

- (void)handleResize:(UIPanGestureRecognizer *)pan {
    if (pan.state == UIGestureRecognizerStateBegan) {
        self.resizeStartSize = self.panelFrame.size;
        return;
    }
    CGPoint t = [pan translationInView:self.view];
    CGFloat maxW = self.view.bounds.size.width - 12.0;
    CGFloat maxH = self.view.bounds.size.height - 80.0;
    CGFloat w = MAX(240.0, MIN(maxW, self.resizeStartSize.width + t.x));
    CGFloat h = MAX(260.0, MIN(maxH, self.resizeStartSize.height + t.y));
    self.panelFrame = CGRectMake(self.panelFrame.origin.x, self.panelFrame.origin.y, w, h);
    [self applyPanelFrame];
    if (pan.state == UIGestureRecognizerStateEnded || pan.state == UIGestureRecognizerStateCancelled) {
        [self saveFrame];
    }
}

- (BOOL)nearEdge {
    CGFloat width = self.view.bounds.size.width;
    CGFloat left = CGRectGetMinX(self.panelFrame);
    CGFloat right = width - CGRectGetMaxX(self.panelFrame);
    return left < 24.0 || right < 24.0;
}

- (void)collapse {
    self.collapsed = YES;
    self.panel.hidden = YES;
    self.miniButton.hidden = NO;
    [self layoutMiniButton];
}

- (void)layoutMiniButton {
    if (!self.didLayout) {
        return;
    }
    CGFloat width = self.view.bounds.size.width;
    CGFloat height = self.view.bounds.size.height;
    CGFloat cy = self.panelFrame.origin.y + self.panelFrame.size.height / 2.0;
    cy = MAX(54.0, MIN(height - 54.0, cy));
    CGFloat cx = (CGRectGetMidX(self.panelFrame) < width / 2.0) ? 30.0 : (width - 30.0);
    self.miniButton.center = CGPointMake(cx, cy);
}

- (void)expandFromCollapse {
    self.collapsed = NO;
    self.miniButton.hidden = YES;
    self.panel.hidden = NO;
    [self applyPanelFrame];
}

- (void)saveFrame {
    CGSize bounds = self.view.bounds.size;
    if (bounds.width < 1.0 || bounds.height < 1.0) {
        return;
    }
    MuseSettings *settings = [MuseSettings shared];
    settings.windowWidth = self.panelFrame.size.width;
    settings.windowHeight = self.panelFrame.size.height;
    settings.centerXRatio = (self.panelFrame.origin.x + self.panelFrame.size.width / 2.0) / bounds.width;
    settings.centerYRatio = (self.panelFrame.origin.y + self.panelFrame.size.height / 2.0) / bounds.height;
    [settings save];
}

#pragma mark WK delegates

- (WKWebView *)webView:(WKWebView *)webView
    createWebViewWithConfiguration:(WKWebViewConfiguration *)configuration
               forNavigationAction:(WKNavigationAction *)navigationAction
                    windowFeatures:(WKWindowFeatures *)windowFeatures {
    if (navigationAction.targetFrame == nil) {
        [webView loadRequest:navigationAction.request];
    }
    return nil;
}

- (void)webView:(WKWebView *)webView
    runOpenPanelWithParameters:(id)parameters
             initiatedByFrame:(WKFrameInfo *)frame
            completionHandler:(void (^)(NSArray<NSURL *> *))completionHandler {
    self.fileCompletion = completionHandler;
    UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc]
        initWithForOpeningContentTypes:@[[UTType image], [UTType movie], [UTType data]]
                               asCopy:YES];
    picker.delegate = self;
    picker.allowsMultipleSelection = NO;
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    if (self.fileCompletion) {
        self.fileCompletion(urls);
        self.fileCompletion = nil;
    }
}

- (void)documentPickerWasCancelled:(UIDocumentPickerViewController *)controller {
    if (self.fileCompletion) {
        self.fileCompletion(nil);
        self.fileCompletion = nil;
    }
}

- (void)webView:(WKWebView *)webView didFinishNavigation:(WKNavigation *)navigation {
    [self applyAppearance];
}

@end

#pragma mark - Settings screen

@interface MuseGradientView : UIView
@end

@implementation MuseGradientView

+ (Class)layerClass {
    return [CAGradientLayer class];
}

@end

@interface MuseSettingsViewController : UIViewController <PHPickerViewControllerDelegate>
@property (nonatomic, strong) UIBarButtonItem *doneItem;
@property (nonatomic, strong) UIImageView *previewView;
@property (nonatomic, strong) UILabel *stateLabel;
@property (nonatomic, strong) UIButton *clearButton;
@property (nonatomic, strong) UISlider *opacitySlider;
@property (nonatomic, strong) UILabel *opacityLabel;
@property (nonatomic, strong) UISlider *zoomSlider;
@property (nonatomic, strong) UILabel *zoomLabel;
@property (nonatomic, strong) UISegmentedControl *darkControl;
@property (nonatomic, strong) UISwitch *hideHeaderSwitch;
@property (nonatomic, strong) UISwitch *collapseSwitch;
@end

@implementation MuseSettingsViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor systemGroupedBackgroundColor];
    self.title = @"Muse 设置";

    self.doneItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone target:self action:@selector(doneTapped)];
    self.navigationItem.rightBarButtonItem = self.doneItem;

    UIScrollView *scroll = [[UIScrollView alloc] init];
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    scroll.alwaysBounceVertical = YES;
    [self.view addSubview:scroll];

    UIStackView *stack = [[UIStackView alloc] init];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 16.0;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [scroll addSubview:stack];

    [NSLayoutConstraint activateConstraints:@[
        [scroll.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [scroll.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [stack.topAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.topAnchor constant:14.0],
        [stack.leadingAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.leadingAnchor constant:16.0],
        [stack.trailingAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.trailingAnchor constant:-16.0],
        [stack.bottomAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.bottomAnchor constant:-28.0]
    ]];

    [stack addArrangedSubview:[self heroCard]];
    [stack addArrangedSubview:[self iconCard]];
    [stack addArrangedSubview:[self windowCard]];
    [stack addArrangedSubview:[self resetCard]];

    UILabel *footer = [[UILabel alloc] init];
    footer.text = @"点悬浮球 → 悬浮小窗打开 meta.ai；长按悬浮球 → 本设置页。小窗可拖动、右下角可缩放，拖到屏幕边缘会收起成小圆点。";
    footer.font = [UIFont systemFontOfSize:12];
    footer.textColor = [UIColor tertiaryLabelColor];
    footer.numberOfLines = 0;
    footer.textAlignment = NSTextAlignmentCenter;
    [stack addArrangedSubview:footer];

    [self syncControls];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    BOOL pushed = self.navigationController.viewControllers.count > 1;
    self.navigationItem.rightBarButtonItem = pushed ? nil : self.doneItem;
    [self syncControls];
}

- (void)doneTapped {
    if (self.navigationController.viewControllers.count > 1) {
        [self.navigationController popViewControllerAnimated:YES];
    } else {
        [self dismissViewControllerAnimated:YES completion:nil];
    }
}

#pragma mark - cards

- (UIView *)heroCard {
    MuseGradientView *hero = [[MuseGradientView alloc] init];
    hero.layer.cornerRadius = 22.0;
    hero.layer.masksToBounds = YES;
    hero.translatesAutoresizingMaskIntoConstraints = NO;

    CAGradientLayer *layer = (CAGradientLayer *)hero.layer;
    layer.colors = @[
        (id)[UIColor colorWithRed:0.03 green:0.42 blue:1.0 alpha:1.0].CGColor,
        (id)[UIColor colorWithRed:0.58 green:0.24 blue:0.98 alpha:1.0].CGColor
    ];
    layer.startPoint = CGPointMake(0, 0);
    layer.endPoint = CGPointMake(1, 1);

    UIImageView *logo = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"sparkles"]];
    logo.tintColor = [UIColor whiteColor];
    logo.contentMode = UIViewContentModeScaleAspectFit;
    logo.translatesAutoresizingMaskIntoConstraints = NO;

    UILabel *title = [[UILabel alloc] init];
    title.text = @"Muse";
    title.font = [UIFont systemFontOfSize:26 weight:UIFontWeightBold];
    title.textColor = [UIColor whiteColor];
    title.translatesAutoresizingMaskIntoConstraints = NO;

    UILabel *subtitle = [[UILabel alloc] init];
    subtitle.text = @"微信里的 meta.ai 悬浮窗";
    subtitle.font = [UIFont systemFontOfSize:13 weight:UIFontWeightMedium];
    subtitle.textColor = [UIColor colorWithWhite:1.0 alpha:0.82];
    subtitle.translatesAutoresizingMaskIntoConstraints = NO;

    UILabel *version = [[UILabel alloc] init];
    version.text = @"v2.0.0";
    version.font = [UIFont systemFontOfSize:11 weight:UIFontWeightSemibold];
    version.textColor = [UIColor whiteColor];
    version.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.18];
    version.layer.cornerRadius = 10.0;
    version.layer.masksToBounds = YES;
    version.textAlignment = NSTextAlignmentCenter;
    version.translatesAutoresizingMaskIntoConstraints = NO;

    [hero addSubview:logo];
    [hero addSubview:title];
    [hero addSubview:subtitle];
    [hero addSubview:version];

    [NSLayoutConstraint activateConstraints:@[
        [hero.heightAnchor constraintEqualToConstant:116.0],
        [logo.leadingAnchor constraintEqualToAnchor:hero.leadingAnchor constant:20.0],
        [logo.centerYAnchor constraintEqualToAnchor:hero.centerYAnchor],
        [logo.widthAnchor constraintEqualToConstant:38.0],
        [logo.heightAnchor constraintEqualToConstant:38.0],
        [title.leadingAnchor constraintEqualToAnchor:logo.trailingAnchor constant:12.0],
        [title.topAnchor constraintEqualToAnchor:hero.topAnchor constant:30.0],
        [subtitle.leadingAnchor constraintEqualToAnchor:title.leadingAnchor],
        [subtitle.topAnchor constraintEqualToAnchor:title.bottomAnchor constant:4.0],
        [version.trailingAnchor constraintEqualToAnchor:hero.trailingAnchor constant:-16.0],
        [version.centerYAnchor constraintEqualToAnchor:hero.centerYAnchor],
        [version.widthAnchor constraintEqualToConstant:58.0],
        [version.heightAnchor constraintEqualToConstant:22.0]
    ]];
    return hero;
}

- (UIView *)iconCard {
    UILabel *caption = [self caption:@"悬浮图标"];

    UIView *previewBox = [[UIView alloc] init];
    UIImageView *preview = [[UIImageView alloc] init];
    preview.translatesAutoresizingMaskIntoConstraints = NO;
    preview.contentMode = UIViewContentModeScaleAspectFit;
    [previewBox addSubview:preview];
    self.previewView = preview;

    [NSLayoutConstraint activateConstraints:@[
        [preview.centerXAnchor constraintEqualToAnchor:previewBox.centerXAnchor],
        [preview.topAnchor constraintEqualToAnchor:previewBox.topAnchor constant:4.0],
        [preview.bottomAnchor constraintEqualToAnchor:previewBox.bottomAnchor constant:-4.0],
        [preview.widthAnchor constraintEqualToConstant:76.0],
        [preview.heightAnchor constraintEqualToConstant:76.0],
        [previewBox.heightAnchor constraintEqualToConstant:92.0]
    ]];

    UILabel *state = [[UILabel alloc] init];
    state.font = [UIFont systemFontOfSize:12];
    state.textColor = [UIColor secondaryLabelColor];
    state.textAlignment = NSTextAlignmentCenter;
    self.stateLabel = state;

    UIButton *pick = [UIButton buttonWithType:UIButtonTypeSystem];
    [pick setTitle:@"选择图片（PNG / GIF）" forState:UIControlStateNormal];
    pick.titleLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    pick.contentEdgeInsets = UIEdgeInsetsMake(9, 0, 9, 0);
    pick.backgroundColor = [UIColor tertiarySystemFillColor];
    pick.layer.cornerRadius = 12.0;
    pick.clipsToBounds = YES;
    [pick addTarget:self action:@selector(pickImage) forControlEvents:UIControlEventTouchUpInside];

    UIButton *clear = [UIButton buttonWithType:UIButtonTypeSystem];
    [clear setTitle:@"清除图片" forState:UIControlStateNormal];
    [clear setTitleColor:[UIColor systemRedColor] forState:UIControlStateNormal];
    clear.titleLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightMedium];
    clear.contentEdgeInsets = UIEdgeInsetsMake(8, 0, 8, 0);
    [clear addTarget:self action:@selector(clearImage) forControlEvents:UIControlEventTouchUpInside];
    self.clearButton = clear;

    return [self cardWithViews:@[caption, previewBox, state, pick, clear]];
}

- (UIView *)windowCard {
    MuseSettings *settings = [MuseSettings shared];
    UILabel *caption = [self caption:@"小窗"];

    self.opacitySlider = [[UISlider alloc] init];
    self.opacitySlider.minimumValue = 0.5;
    self.opacitySlider.maximumValue = 1.0;
    self.opacitySlider.value = settings.opacity;
    self.opacitySlider.minimumTrackTintColor = [UIColor systemIndigoColor];
    [self.opacitySlider addTarget:self action:@selector(opacityChanged:) forControlEvents:UIControlEventValueChanged];
    self.opacityLabel = [self valueLabel];
    UIView *opacityRow = [self sliderRowWithTitle:@"透明度" slider:self.opacitySlider valueLabel:self.opacityLabel];

    self.zoomSlider = [[UISlider alloc] init];
    self.zoomSlider.minimumValue = 0.8;
    self.zoomSlider.maximumValue = 1.3;
    self.zoomSlider.value = settings.pageZoom;
    self.zoomSlider.minimumTrackTintColor = [UIColor systemIndigoColor];
    [self.zoomSlider addTarget:self action:@selector(zoomChanged:) forControlEvents:UIControlEventValueChanged];
    self.zoomLabel = [self valueLabel];
    UIView *zoomRow = [self sliderRowWithTitle:@"网页缩放" slider:self.zoomSlider valueLabel:self.zoomLabel];

    UILabel *darkTitle = [self rowTitle:@"深色模式"];
    UISegmentedControl *dark = [[UISegmentedControl alloc] initWithItems:@[@"跟随系统", @"深色", @"浅色"]];
    dark.selectedSegmentIndex = MIN(MAX(settings.darkMode, 0), 2);
    [dark addTarget:self action:@selector(darkChanged:) forControlEvents:UIControlEventValueChanged];
    self.darkControl = dark;

    self.hideHeaderSwitch = [[UISwitch alloc] init];
    self.hideHeaderSwitch.on = settings.hideWebHeader;
    self.hideHeaderSwitch.onTintColor = [UIColor systemIndigoColor];
    [self.hideHeaderSwitch addTarget:self action:@selector(hideHeaderChanged:) forControlEvents:UIControlEventValueChanged];
    UIView *hideRow = [self switchRowWithTitle:@"隐藏网页顶栏" toggle:self.hideHeaderSwitch];

    self.collapseSwitch = [[UISwitch alloc] init];
    self.collapseSwitch.on = settings.edgeCollapse;
    self.collapseSwitch.onTintColor = [UIColor systemIndigoColor];
    [self.collapseSwitch addTarget:self action:@selector(collapseChanged:) forControlEvents:UIControlEventValueChanged];
    UIView *collapseRow = [self switchRowWithTitle:@"拖到边缘自动收起" toggle:self.collapseSwitch];

    UILabel *hint = [[UILabel alloc] init];
    hint.text = @"小窗大小和位置也可直接拖拽/拖动右下角调整，会自动记住。";
    hint.font = [UIFont systemFontOfSize:11.5];
    hint.textColor = [UIColor tertiaryLabelColor];
    hint.numberOfLines = 0;

    return [self cardWithViews:@[caption, opacityRow, zoomRow, darkTitle, dark, hideRow, collapseRow, hint]];
}

- (UIView *)resetCard {
    UIButton *reset = [UIButton buttonWithType:UIButtonTypeSystem];
    [reset setTitle:@"恢复全部默认" forState:UIControlStateNormal];
    [reset setTitleColor:[UIColor systemRedColor] forState:UIControlStateNormal];
    reset.titleLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    reset.contentEdgeInsets = UIEdgeInsetsMake(8, 0, 8, 0);
    [reset addTarget:self action:@selector(resetTapped) forControlEvents:UIControlEventTouchUpInside];
    return [self cardWithViews:@[reset]];
}

#pragma mark - helpers

- (UILabel *)caption:(NSString *)text {
    UILabel *label = [[UILabel alloc] init];
    label.text = text;
    label.font = [UIFont systemFontOfSize:12 weight:UIFontWeightSemibold];
    label.textColor = [UIColor secondaryLabelColor];
    return label;
}

- (UILabel *)rowTitle:(NSString *)text {
    UILabel *label = [[UILabel alloc] init];
    label.text = text;
    label.font = [UIFont systemFontOfSize:15];
    label.textColor = [UIColor labelColor];
    return label;
}

- (UILabel *)valueLabel {
    UILabel *label = [[UILabel alloc] init];
    label.font = [UIFont monospacedDigitSystemFontOfSize:12 weight:UIFontWeightMedium];
    label.textColor = [UIColor secondaryLabelColor];
    label.textAlignment = NSTextAlignmentRight;
    label.translatesAutoresizingMaskIntoConstraints = NO;
    [label.widthAnchor constraintEqualToConstant:48.0].active = YES;
    return label;
}

- (UIView *)sliderRowWithTitle:(NSString *)title slider:(UISlider *)slider valueLabel:(UILabel *)valueLabel {
    UILabel *label = [self rowTitle:title];
    label.translatesAutoresizingMaskIntoConstraints = NO;
    [label.widthAnchor constraintEqualToConstant:66.0].active = YES;
    slider.translatesAutoresizingMaskIntoConstraints = NO;

    UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[label, slider, valueLabel]];
    row.axis = UILayoutConstraintAxisHorizontal;
    row.alignment = UIStackViewAlignmentCenter;
    row.spacing = 10.0;
    return row;
}

- (UIView *)switchRowWithTitle:(NSString *)title toggle:(UISwitch *)toggle {
    UILabel *label = [self rowTitle:title];
    [label setContentHuggingPriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
    UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[label, toggle]];
    row.axis = UILayoutConstraintAxisHorizontal;
    row.alignment = UIStackViewAlignmentCenter;
    return row;
}

- (UIView *)cardWithViews:(NSArray<UIView *> *)views {
    UIView *card = [[UIView alloc] init];
    card.backgroundColor = [UIColor secondarySystemGroupedBackgroundColor];
    card.layer.cornerRadius = 18.0;
    card.translatesAutoresizingMaskIntoConstraints = NO;

    UIStackView *inner = [[UIStackView alloc] initWithArrangedSubviews:views];
    inner.axis = UILayoutConstraintAxisVertical;
    inner.spacing = 12.0;
    inner.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:inner];

    [NSLayoutConstraint activateConstraints:@[
        [inner.topAnchor constraintEqualToAnchor:card.topAnchor constant:16.0],
        [inner.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:16.0],
        [inner.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-16.0],
        [inner.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-16.0]
    ]];
    return card;
}

#pragma mark - actions

- (void)opacityChanged:(UISlider *)slider {
    [MuseSettings shared].opacity = slider.value;
    self.opacityLabel.text = [NSString stringWithFormat:@"%.0f%%", slider.value * 100.0];
    [[MuseSettings shared] save];
}

- (void)zoomChanged:(UISlider *)slider {
    [MuseSettings shared].pageZoom = slider.value;
    self.zoomLabel.text = [NSString stringWithFormat:@"%.2f×", slider.value];
    [[MuseSettings shared] save];
}

- (void)darkChanged:(UISegmentedControl *)sender {
    [MuseSettings shared].darkMode = sender.selectedSegmentIndex;
    [[MuseSettings shared] save];
}

- (void)hideHeaderChanged:(UISwitch *)sender {
    [MuseSettings shared].hideWebHeader = sender.isOn;
    [[MuseSettings shared] save];
}

- (void)collapseChanged:(UISwitch *)sender {
    [MuseSettings shared].edgeCollapse = sender.isOn;
    [[MuseSettings shared] save];
}

- (void)resetTapped {
    [[MuseSettings shared] reset];
    [self syncControls];
}

- (void)syncControls {
    MuseSettings *settings = [MuseSettings shared];
    self.opacitySlider.value = settings.opacity;
    self.opacityLabel.text = [NSString stringWithFormat:@"%.0f%%", settings.opacity * 100.0];
    self.zoomSlider.value = settings.pageZoom;
    self.zoomLabel.text = [NSString stringWithFormat:@"%.2f×", settings.pageZoom];
    self.darkControl.selectedSegmentIndex = MIN(MAX(settings.darkMode, 0), 2);
    self.hideHeaderSwitch.on = settings.hideWebHeader;
    self.collapseSwitch.on = settings.edgeCollapse;

    NSData *data = [[MuseSettings shared] iconData];
    if (data.length == 0) {
        self.previewView.image = nil;
        self.stateLabel.text = @"未选择图片（使用默认图标）";
        self.clearButton.enabled = NO;
    } else {
        self.previewView.image = MuseImageFromData(data);
        self.stateLabel.text = @"已选择自定义图标";
        self.clearButton.enabled = YES;
    }
}

- (void)pickImage {
    PHPickerConfiguration *config = [[PHPickerConfiguration alloc] init];
    config.filter = [PHPickerFilter imagesFilter];
    config.selectionLimit = 1;
    PHPickerViewController *picker = [[PHPickerViewController alloc] initWithConfiguration:config];
    picker.delegate = self;
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)clearImage {
    [[MuseSettings shared] clearIcon];
    [self syncControls];
}

- (void)picker:(PHPickerViewController *)picker didFinishPicking:(NSArray<PHPickerResult *> *)results {
    [picker dismissViewControllerAnimated:YES completion:nil];
    if (results.count == 0) {
        return;
    }
    NSItemProvider *provider = results.firstObject.itemProvider;
    NSString *typeIdentifier = provider.registeredTypeIdentifiers.firstObject;
    if (typeIdentifier.length == 0) {
        typeIdentifier = @"public.image";
    }
    __weak typeof(self) weakSelf = self;
    [provider loadDataRepresentationForTypeIdentifier:typeIdentifier completionHandler:^(NSData *data, NSError *error) {
        if (data.length == 0) {
            return;
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            [[MuseSettings shared] saveIconData:data];
            [weakSelf syncControls];
        });
    }];
}

@end

#pragma mark - Overlay

@interface MusePassthroughView : UIView
@end

@implementation MusePassthroughView

- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *hit = [super hitTest:point withEvent:event];
    return hit == self ? nil : hit;
}

@end

@interface MuseOverlayWindow : UIWindow
@end

@implementation MuseOverlayWindow

- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *hit = [super hitTest:point withEvent:event];
    if (hit == self) {
        return nil;
    }
    return hit;
}

@end

@interface MuseOverlayRootController : UIViewController
@property (nonatomic, copy) void (^layoutBlock)(void);
@end

@implementation MuseOverlayRootController

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    if (self.layoutBlock) {
        self.layoutBlock();
    }
}

@end

@interface MuseOverlay : NSObject
+ (instancetype)shared;
- (void)install;
- (void)applySettings;
@end

@interface MuseOverlay ()
@property (nonatomic, strong) UIWindow *window;
@property (nonatomic, strong) UIButton *button;
@property (nonatomic, strong) CAGradientLayer *gradient;
@property (nonatomic, strong) UIImageView *iconView;
@property (nonatomic, assign) CGPoint savedCenter;
@property (nonatomic, assign) NSInteger retries;
@property (nonatomic, assign) BOOL didToast;
@property (nonatomic, strong) NSMutableArray<MuseFloatyViewController *> *floatControllers;
@property (nonatomic, strong) NSMutableArray<UIWindow *> *floatWindows;
@property (nonatomic, weak) UIWindow *previousKeyWindow;
@end

@implementation MuseOverlay

+ (instancetype)shared {
    static MuseOverlay *instance;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[MuseOverlay alloc] init];
    });
    return instance;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        self.floatControllers = [NSMutableArray array];
        self.floatWindows = [NSMutableArray array];
        [[NSNotificationCenter defaultCenter] addObserverForName:kMuseSettingsChanged
                                                          object:nil
                                                           queue:[NSOperationQueue mainQueue]
                                                      usingBlock:^(NSNotification *note) {
            [[MuseOverlay shared] applySettings];
        }];
    }
    return self;
}

- (UIWindowScene *)activeScene {
    for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
        if (scene.activationState == UISceneActivationStateForegroundActive && [scene isKindOfClass:[UIWindowScene class]]) {
            return (UIWindowScene *)scene;
        }
    }
    for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
        if ([scene isKindOfClass:[UIWindowScene class]]) {
            return (UIWindowScene *)scene;
        }
    }
    return nil;
}

- (UIWindow *)currentKeyWindow {
    for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
        if (![scene isKindOfClass:[UIWindowScene class]]) {
            continue;
        }
        for (UIWindow *window in ((UIWindowScene *)scene).windows) {
            if (window.isKeyWindow) {
                return window;
            }
        }
    }
    for (UIWindow *window in [UIApplication sharedApplication].windows) {
        if (window.isKeyWindow) {
            return window;
        }
    }
    return nil;
}

- (void)install {
    if (self.window) {
        self.window.hidden = (self.floatWindows.count > 0);
        return;
    }

    UIWindowScene *scene = [self activeScene];
    UIWindow *keyWindow = [self currentKeyWindow];
    if (!scene && !keyWindow) {
        if (self.retries < 30) {
            self.retries += 1;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                [[MuseOverlay shared] install];
            });
        }
        return;
    }
    self.retries = 0;

    MuseOverlayWindow *win;
    if (scene) {
        win = [[MuseOverlayWindow alloc] initWithWindowScene:scene];
    } else {
        win = [[MuseOverlayWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
    }
    win.windowLevel = UIWindowLevelAlert - 100;
    win.backgroundColor = [UIColor clearColor];

    MuseOverlayRootController *root = [[MuseOverlayRootController alloc] init];
    root.view = [[MusePassthroughView alloc] initWithFrame:[UIScreen mainScreen].bounds];
    root.view.backgroundColor = [UIColor clearColor];
    win.rootViewController = root;
    self.window = win;

    UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
    button.layer.masksToBounds = YES;

    CAGradientLayer *gradient = [CAGradientLayer layer];
    gradient.colors = @[
        (id)[UIColor colorWithRed:0.03 green:0.42 blue:1.0 alpha:1.0].CGColor,
        (id)[UIColor colorWithRed:0.58 green:0.24 blue:0.98 alpha:1.0].CGColor
    ];
    gradient.startPoint = CGPointMake(0, 0);
    gradient.endPoint = CGPointMake(1, 1);
    [button.layer addSublayer:gradient];
    self.gradient = gradient;

    [button addTarget:self action:@selector(openMuse) forControlEvents:UIControlEventTouchUpInside];
    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handlePan:)];
    [button addGestureRecognizer:pan];
    UILongPressGestureRecognizer *longPress = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(handleLongPress:)];
    longPress.minimumPressDuration = 0.45;
    [button addGestureRecognizer:longPress];

    [root.view addSubview:button];
    self.button = button;

    UIImageView *iconView = [[UIImageView alloc] init];
    iconView.contentMode = UIViewContentModeScaleAspectFit;
    iconView.userInteractionEnabled = NO;
    iconView.frame = button.bounds;
    [button addSubview:iconView];
    self.iconView = iconView;

    CGSize screen = [UIScreen mainScreen].bounds.size;
    self.savedCenter = CGPointMake(screen.width - 44.0, screen.height * 0.6);

    __weak typeof(self) weakSelf = self;
    root.layoutBlock = ^{
        [weakSelf layoutButton];
    };

    [self applySettings];

    win.hidden = NO;
    [self layoutButton];
    [self showLoadedToast];
}

- (void)applySettings {
    if (!self.button) {
        return;
    }
    const CGFloat size = 56.0;
    self.button.bounds = CGRectMake(0, 0, size, size);
    self.iconView.frame = self.button.bounds;

    NSData *data = [[MuseSettings shared] iconData];
    UIImage *image = data.length > 0 ? MuseImageFromData(data) : nil;

    if (image) {
        self.gradient.hidden = YES;
        self.button.layer.cornerRadius = 0.0;
        self.button.layer.masksToBounds = NO;
        self.button.backgroundColor = [UIColor clearColor];
        [self.button setImage:nil forState:UIControlStateNormal];
        self.iconView.hidden = NO;
        self.iconView.image = image;
    } else {
        self.gradient.hidden = NO;
        self.gradient.frame = self.button.bounds;
        self.gradient.cornerRadius = size / 2.0;
        self.button.layer.cornerRadius = size / 2.0;
        self.button.layer.masksToBounds = YES;
        self.button.backgroundColor = [UIColor clearColor];
        self.iconView.hidden = YES;
        self.iconView.image = nil;
        self.button.tintColor = [UIColor whiteColor];
        [self.button setImage:[UIImage systemImageNamed:@"sparkles"] forState:UIControlStateNormal];
    }

    [self layoutButton];
}

- (void)showLoadedToast {
    if (self.didToast || !self.button || !self.button.superview) {
        return;
    }
    self.didToast = YES;

    UIView *container = self.button.superview;
    UILabel *toast = [[UILabel alloc] init];
    toast.text = @"  Muse 已加载 · 长按悬浮球可设置  ";
    toast.font = [UIFont systemFontOfSize:13 weight:UIFontWeightMedium];
    toast.textColor = [UIColor whiteColor];
    toast.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.72];
    toast.layer.cornerRadius = 15;
    toast.layer.masksToBounds = YES;
    toast.textAlignment = NSTextAlignmentCenter;
    toast.userInteractionEnabled = NO;
    toast.alpha = 0;
    [container addSubview:toast];

    CGSize size = [toast sizeThatFits:CGSizeMake(320, 40)];
    CGFloat width = size.width + 8.0;
    CGFloat top = 60.0;
    UIWindowScene *scene = self.window.windowScene;
    if (scene) {
        top = scene.statusBarManager.statusBarFrame.size.height + 30.0;
    }
    toast.frame = CGRectMake((container.bounds.size.width - width) / 2.0, top, width, 30);

    [UIView animateWithDuration:0.2 animations:^{
        toast.alpha = 1.0;
    } completion:^(BOOL finished) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [UIView animateWithDuration:0.35 animations:^{
                toast.alpha = 0.0;
            } completion:^(BOOL done) {
                [toast removeFromSuperview];
            }];
        });
    }];
}

- (void)layoutButton {
    if (!self.button || !self.button.superview) {
        return;
    }
    UIView *container = self.button.superview;
    CGSize size = container.bounds.size;
    if (size.width < 1.0 || size.height < 1.0) {
        return;
    }

    CGFloat half = MAX(self.button.bounds.size.width, self.button.bounds.size.height) / 2.0;
    CGFloat x = self.savedCenter.x;
    CGFloat y = self.savedCenter.y;
    x = MAX(half + 4.0, MIN(size.width - half - 4.0, x));
    y = MAX(half + 4.0, MIN(size.height - half - 4.0, y));
    self.savedCenter = CGPointMake(x, y);
    self.button.center = CGPointMake(x, y);
}

- (void)handlePan:(UIPanGestureRecognizer *)pan {
    UIView *container = pan.view.superview;
    if (!container) {
        return;
    }

    CGPoint translation = [pan translationInView:container];
    CGPoint center = pan.view.center;
    center.x += translation.x;
    center.y += translation.y;
    pan.view.center = center;
    [pan setTranslation:CGPointZero inView:container];

    if (pan.state == UIGestureRecognizerStateEnded || pan.state == UIGestureRecognizerStateCancelled) {
        CGSize size = container.bounds.size;
        CGFloat half = MAX(self.button.bounds.size.width, self.button.bounds.size.height) / 2.0;
        CGFloat x = pan.view.center.x;
        CGFloat y = pan.view.center.y;
        x = (x < size.width / 2.0) ? (half + 6.0) : (size.width - half - 6.0);
        y = MAX(half + 6.0, MIN(size.height - half - 6.0, y));

        __weak typeof(self) weakSelf = self;
        [UIView animateWithDuration:0.25 animations:^{
            pan.view.center = CGPointMake(x, y);
        } completion:^(BOOL finished) {
            weakSelf.savedCenter = CGPointMake(x, y);
        }];
    }
}

- (void)handleLongPress:(UILongPressGestureRecognizer *)press {
    if (press.state == UIGestureRecognizerStateBegan) {
        [self presentSettings];
    }
}

- (UIViewController *)topViewController {
    UIWindow *keyWindow = [self currentKeyWindow];
    if (!keyWindow) {
        return nil;
    }
    UIViewController *controller = keyWindow.rootViewController;
    while (controller.presentedViewController) {
        controller = controller.presentedViewController;
    }
    return controller;
}

- (void)openMuse {
    UIWindowScene *scene = [self activeScene];
    UIWindow *previous = [self currentKeyWindow];
    if (!scene && !previous) {
        return;
    }
    if (self.floatWindows.count == 0) {
        self.previousKeyWindow = previous;
    }

    MuseOverlayWindow *win;
    if (scene) {
        win = [[MuseOverlayWindow alloc] initWithWindowScene:scene];
    } else {
        win = [[MuseOverlayWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
    }
    win.windowLevel = UIWindowLevelAlert - 50;
    win.backgroundColor = [UIColor clearColor];

    MuseFloatyViewController *controller = [[MuseFloatyViewController alloc] init];
    win.rootViewController = controller;

    __weak typeof(self) weakSelf = self;
    __weak MuseFloatyViewController *weakController = controller;
    controller.onClose = ^{
        [weakSelf closeFloaty:weakController];
    };
    controller.onExpand = ^{
        [weakSelf expandFloaty:weakController];
    };
    controller.onSettings = ^{
        [weakSelf presentSettings];
    };
    controller.onNewWindow = ^{
        [weakSelf openMuse];
    };

    [self.floatControllers addObject:controller];
    [self.floatWindows addObject:win];

    win.hidden = NO;
    [win makeKeyAndVisible];
    self.window.hidden = YES;
}

- (void)closeFloaty:(MuseFloatyViewController *)controller {
    if (!controller) {
        return;
    }
    NSUInteger index = [self.floatControllers indexOfObject:controller];
    if (index == NSNotFound) {
        return;
    }
    UIWindow *win = self.floatWindows[index];
    win.hidden = YES;
    [self.floatControllers removeObjectAtIndex:index];
    [self.floatWindows removeObjectAtIndex:index];
    if (self.floatControllers.count == 0) {
        self.window.hidden = NO;
        if (self.previousKeyWindow && !self.previousKeyWindow.hidden) {
            [self.previousKeyWindow makeKeyWindow];
        }
        self.previousKeyWindow = nil;
    }
}

- (void)expandFloaty:(MuseFloatyViewController *)controller {
    [self closeFloaty:controller];
    dispatch_async(dispatch_get_main_queue(), ^{
        [self presentFullScreen];
    });
}

- (void)presentFullScreen {
    UIViewController *top = [self topViewController];
    if (!top) {
        return;
    }
    MuseBrowserViewController *controller = [[MuseBrowserViewController alloc] init];
    controller.modalPresentationStyle = UIModalPresentationFullScreen;
    __weak typeof(self) weakSelf = self;
    controller.onClose = ^{
        weakSelf.window.hidden = NO;
    };
    self.window.hidden = YES;
    [top presentViewController:controller animated:YES completion:nil];
}

- (void)presentSettings {
    UIViewController *presenter = [self topViewController];
    if (!presenter) {
        return;
    }
    if ([presenter isKindOfClass:[UINavigationController class]]) {
        UINavigationController *nav = (UINavigationController *)presenter;
        if ([nav.topViewController isKindOfClass:[MuseSettingsViewController class]]) {
            return;
        }
    }

    MuseSettingsViewController *controller = [[MuseSettingsViewController alloc] init];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:controller];
    nav.modalPresentationStyle = UIModalPresentationPageSheet;
    [presenter presentViewController:nav animated:YES completion:nil];
}

@end

#pragma mark - WCPlugins registration

static BOOL gMuseWCPluginsRegistered = NO;

static BOOL MuseRegisterWCPlugins(void) {
    if (gMuseWCPluginsRegistered) {
        return YES;
    }
    Class managerClass = NSClassFromString(@"WCPluginsMgr");
    if (!managerClass) {
        return NO;
    }

    id manager = nil;
    BOOL rewriteVariant = NO;
    SEL sharedMgrSelector = NSSelectorFromString(@"sharedMgr");
    SEL sharedInstanceSelector = NSSelectorFromString(@"sharedInstance");
    if ([managerClass respondsToSelector:sharedMgrSelector]) {
        manager = ((id (*)(id, SEL))objc_msgSend)((id)managerClass, sharedMgrSelector);
        rewriteVariant = YES;
    } else if ([managerClass respondsToSelector:sharedInstanceSelector]) {
        manager = ((id (*)(id, SEL))objc_msgSend)((id)managerClass, sharedInstanceSelector);
    }
    if (!manager) {
        return NO;
    }

    SEL registerSelector = NSSelectorFromString(@"registerControllerWithTitle:version:controller:");
    if (![manager respondsToSelector:registerSelector]) {
        return NO;
    }

    id controllerArgument = nil;
    if (rewriteVariant) {
        controllerArgument = [[MuseSettingsViewController alloc] init];
    } else {
        controllerArgument = @"MuseSettingsViewController";
    }

    NSMethodSignature *signature = [manager methodSignatureForSelector:registerSelector];
    if (!signature) {
        return NO;
    }
    NSInvocation *invocation = [NSInvocation invocationWithMethodSignature:signature];
    invocation.target = manager;
    invocation.selector = registerSelector;
    NSString *title = @"Muse";
    NSString *version = @"2.0.0";
    [invocation setArgument:&title atIndex:2];
    [invocation setArgument:&version atIndex:3];
    [invocation setArgument:&controllerArgument atIndex:4];
    [invocation invoke];

    gMuseWCPluginsRegistered = YES;
    return YES;
}

static void MuseRegisterWCPluginsWithRetry(NSInteger attempt) {
    if (MuseRegisterWCPlugins()) {
        return;
    }
    if (attempt < 30) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            MuseRegisterWCPluginsWithRetry(attempt + 1);
        });
    }
}

#pragma mark - Entry

static void MuseInstallAfter(double seconds) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(seconds * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [[MuseOverlay shared] install];
    });
}

__attribute__((constructor))
static void MusePluginInit(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
        void (^handler)(NSNotification *) = ^(NSNotification *note) {
            MuseInstallAfter(0.3);
            MuseRegisterWCPluginsWithRetry(0);
        };
        [center addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:[NSOperationQueue mainQueue] usingBlock:handler];
        [center addObserverForName:UIWindowDidBecomeKeyNotification object:nil queue:[NSOperationQueue mainQueue] usingBlock:handler];
        [center addObserverForName:UIApplicationDidFinishLaunchingNotification object:nil queue:[NSOperationQueue mainQueue] usingBlock:handler];
        [center addObserverForName:UISceneDidActivateNotification object:nil queue:[NSOperationQueue mainQueue] usingBlock:handler];

        MuseInstallAfter(1.0);
        MuseInstallAfter(2.5);
        MuseRegisterWCPluginsWithRetry(0);
    });
}
