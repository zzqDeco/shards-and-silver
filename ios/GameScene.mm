#import <UIKit/UIKit.h>
#include <SDL.h>
#include <SDL_syswm.h>

// SDL 2 runs the app delegate and owns one window. Keep its existing view
// controller, touch handlers and Vulkan layer when UIKit reconnects the scene.
@interface ShardsScene : UIResponder <UIWindowSceneDelegate>
@property(nonatomic, strong) UIWindow *window;
@end

static __weak UIWindowScene *gameScene;
static __weak UIWindow *gameWindow;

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
