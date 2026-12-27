package com.adobe.pixelperfect
{
   import flash.display.NativeWindow;
   import flash.display.NativeWindowInitOptions;
   import flash.display.NativeWindowSystemChrome;
   import flash.display.NativeWindowType;
   import flash.display.StageAlign;
   import flash.display.StageScaleMode;
   import flash.events.NativeWindowBoundsEvent;
   import flash.html.HTMLLoader;
   import flash.net.URLRequest;
   
   public class HelpWindow extends NativeWindow
   {
      
      private const WIDTH:uint = 300;
      
      private const HEIGHT:uint = 325;
      
      private var html:HTMLLoader;
      
      public function HelpWindow()
      {
         var _loc1_:NativeWindowInitOptions = new NativeWindowInitOptions();
         _loc1_.type = NativeWindowType.UTILITY;
         _loc1_.systemChrome = NativeWindowSystemChrome.STANDARD;
         _loc1_.transparent = false;
         _loc1_.resizable = false;
         super(_loc1_);
         this.width = this.WIDTH;
         this.height = this.HEIGHT;
         this.addEventListener(NativeWindowBoundsEvent.RESIZING,this.onResize);
         this.html = new HTMLLoader();
         this.html.x = 0;
         this.html.y = 0;
         this.html.width = this.WIDTH;
         this.html.height = this.HEIGHT;
         this.html.navigateInSystemBrowser = true;
         this.html.load(new URLRequest("help.html"));
         this.stage.align = StageAlign.TOP_LEFT;
         this.stage.scaleMode = StageScaleMode.NO_SCALE;
         this.stage.addChild(this.html);
      }
      
      private function onResize(param1:NativeWindowBoundsEvent) : void
      {
         this.html.width = this.width;
         this.html.height = this.height;
      }
   }
}

