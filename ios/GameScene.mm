#import <UIKit/UIKit.h>
#include <math.h>
#include <SDL.h>
#include <SDL_syswm.h>

// SDL 2 runs the app delegate and owns one window. Keep its existing view
// controller, touch handlers and Vulkan layer when UIKit reconnects the scene.
@interface ShardsScene : UIResponder <UIWindowSceneDelegate>
@property(nonatomic, strong) UIWindow *window;
@end

static __weak UIWindowScene *gameScene;
static __weak UIWindow *gameWindow;
static UIImpactFeedbackGenerator *feedback;
static __weak UIWindow *feedbackWindow;

// Only a local aim-to-shot transition reaches this hook. Keep the generator
// attached to this scene and respect the system's haptic feedback settings.
extern "C" void impact_crest(float power) {
    UIWindow *window = gameWindow;
    if (!window) return;
    if (!feedback || feedbackWindow != window) {
        if (@available(iOS 17.5, *)) {
            feedback = [UIImpactFeedbackGenerator feedbackGeneratorWithStyle:UIImpactFeedbackStyleRigid
                                                                    forView:window];
        } else {
            feedback = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleRigid];
        }
        feedbackWindow = window;
    }
    const CGFloat intensity = fmin(1.0, fmax(0.0, 0.24 + 0.76 * power));
    [feedback impactOccurredWithIntensity:intensity];
}

static void bindScene(UIWindow *window, UIWindowScene *scene) {
    window.windowScene = scene;
    window.frame = scene.coordinateSpace.bounds;
    ((ShardsScene *)scene.delegate).window = window;
    [window layoutIfNeeded];
}

@implementation ShardsScene
- (void)scene:(UIScene *)scene willConnectToSession:(UISceneSession *)session
      options:(UISceneConnectionOptions *)options {
    gameScene = (UIWindowScene *)scene;
    if (gameWindow) {
        bindScene(gameWindow, gameScene);
        [gameWindow makeKeyAndVisible];
    }
}

- (void)sceneDidDisconnect:(UIScene *)scene {
    if (scene != gameScene) return;
    self.window = nil;
    gameScene = nil;
    feedback = nil;
    feedbackWindow = nil;
}
@end

bool attachGameWindow(SDL_Window *window) {
    SDL_SysWMinfo info{};
    SDL_VERSION(&info.version);
    if (!SDL_GetWindowWMInfo(window, &info)) return false;
    gameWindow = info.info.uikit.window;
    if (gameScene) bindScene(gameWindow, gameScene);
    return true;
}
