package com.adobe.pixelperfect
{
   import flash.display.NativeWindow;
   import flash.display.NativeWindowInitOptions;
   import flash.display.NativeWindowSystemChrome;
   import flash.display.NativeWindowType;
   import flash.display.Screen;
   import flash.display.Sprite;
   import flash.display.StageAlign;
   import flash.display.StageScaleMode;
   import flash.geom.Rectangle;
   import flash.text.TextField;
   import flash.text.TextFormat;
   
   public class Tooltip extends NativeWindow
   {
      
      private const WIDTH:uint = 100;
      
      private const HEIGHT:uint = 30;
      
      private var textField:TextField;
      
      private var canvas:Sprite;
      
      public function Tooltip()
      {
         var _loc6_:Tooltip = null;
         var _loc1_:NativeWindowInitOptions = new NativeWindowInitOptions();
         _loc1_.type = NativeWindowType.LIGHTWEIGHT;
         _loc1_.systemChrome = NativeWindowSystemChrome.NONE;
         _loc1_.transparent = true;
         super(_loc1_);
         var _loc2_:Rectangle = Screen.mainScreen.visibleBounds;
         var _loc3_:uint = _loc2_.y + 2;
         var _loc4_:uint = _loc2_.x + 2;
         var _loc5_:Array = TooltipRegistry.getInstance().getAll();
         for each(_loc6_ in _loc5_)
         {
            if(_loc6_.y == _loc3_)
            {
               _loc3_ += this.HEIGHT + 2;
            }
         }
         this.x = _loc4_;
         this.y = _loc3_;
         this.width = this.WIDTH;
         this.height = this.HEIGHT;
         this.alwaysInFront = true;
         this.draw();
      }
      
      private function draw() : void
      {
         this.canvas = new Sprite();
         this.canvas.x = 0;
         this.canvas.y = 0;
         this.canvas.graphics.beginFill(0,0.75);
         this.canvas.graphics.drawRoundRect(0,0,this.WIDTH,this.HEIGHT,10,10);
         this.canvas.graphics.endFill();
         this.stage.align = StageAlign.TOP_LEFT;
         this.stage.scaleMode = StageScaleMode.NO_SCALE;
         this.stage.addChild(this.canvas);
         var _loc1_:TextFormat = new TextFormat("Helvetica",15,16777215,true);
         this.textField = new TextField();
         this.textField.defaultTextFormat = _loc1_;
         this.alignText();
         this.canvas.addChild(this.textField);
         TooltipRegistry.getInstance().add(this);
         this.visible = true;
      }
      
      private function alignText() : void
      {
         this.textField.x = this.WIDTH / 2 - this.textField.textWidth / 2 - 2;
         this.textField.y = this.HEIGHT / 2 - this.textField.textHeight / 2 - 2;
      }
      
      public function set text(param1:String) : void
      {
         this.textField.text = param1;
         this.alignText();
      }
      
      override public function close() : void
      {
         TooltipRegistry.getInstance().remove(this);
         super.close();
      }
   }
}

